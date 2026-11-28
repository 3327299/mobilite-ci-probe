#import "GLFWIos.h"
#import <OpenGLES/EAGL.h>
#import <OpenGLES/EAGLDrawable.h>
#import <QuartzCore/QuartzCore.h>
#import <Metal/Metal.h>
#include <dlfcn.h>
#include <pthread.h>
#include <math.h>
#import <dispatch/dispatch.h>

// 输入事件（定义在文件末尾，这里先声明，供 ObjC 分类用）
typedef struct {
    int32_t type, a, b;
    double x, y;
} MobiInputEvent;

void MobiInputPush(int32_t type, int32_t a, int32_t b, double x, double y);
int  MobiInputPop(MobiInputEvent *out);
void MobiInputReset(void);

/*
 * 这份骨架只做一件事：在 iOS 上造出「MC 以为的 GLFW 窗口 + GL 3.x 上下文」。
 *
 * 借鉴点（来自 Amethyst 的 gl_bridge.m / egl_bridge.m）：
 *   1. EGL 符号用 dlopen 取，不硬链接 —— 换 ANGLE / MobileGlues 只换 dylib 路径
 *   2. surface 是 CAMetalLayer（iOS 上唯一能出画面的 layer）
 *   3. EGL_RENDERABLE_TYPE 用 EGL_OPENGL_ES3_BIT，context 用 CLIENT_VERSION=3
 *   4. 桌面 GL 3.2 的翻译交给 MobileGlues / ANGLE，不由我们实现
 *
 * 没做的（必须自己补）：输入事件、光标、全屏切换、窗口 resize 的帧缓冲重建、多线程上下文。
 */

// Built-in EGL over EAGL (MobiEGL.m). iOS ships no libEGL and the system
// OpenGLES.framework exports no egl* symbols, so the glue code always died in
// "EGL symbols missing" before a window could exist.
int   MobiEglIsNative(void);
void *MobiEglSymbol(const char *name);
int   MobiEglSurfaceWidth(void);
int   MobiEglSurfaceHeight(void);
void  MobiEglRebind(void);

typedef void *(*PFN_eglGetDisplay)(void *);
typedef int (*PFN_eglInitialize)(void *, int *, int *);
typedef int (*PFN_eglChooseConfig)(void *, const int *, void **, int, int *);
typedef void *(*PFN_eglCreateWindowSurface)(void *, void *, void *, const int *);
typedef void *(*PFN_eglCreateContext)(void *, void *, void *, const int *);
typedef int (*PFN_eglMakeCurrent)(void *, void *, void *, void *);
typedef int (*PFN_eglSwapBuffers)(void *, void *);
typedef int (*PFN_eglBindAPI)(unsigned);
typedef void *(*PFN_eglGetProcAddress)(const char *);

static void *gEGLLib;
static void *gDisplay, *gSurface, *gContext, *gConfig;
static CALayer *gLayer;
static UIView *gView;
static BOOL gNativeEGL = NO;      // built-in EAGL EGL (MobiEGL.m) instead of a dylib
static int  gFBW = 0, gFBH = 0;   // framebuffer pixels; queried by MC through glfwGetFramebufferSize
static BOOL gShouldClose;
static PFN_eglMakeCurrent pMakeCurrent;
static PFN_eglSwapBuffers pSwap;
static PFN_eglGetProcAddress pGetProcAddress;

// EGL 常量（这里写死数值，避免依赖 EGL 头文件；值取自 EGL 1.5 规范）
enum {
    EGL_NONE_ = 0x3038, EGL_RED_SIZE_ = 0x3024, EGL_GREEN_SIZE_ = 0x3023,
    EGL_BLUE_SIZE_ = 0x3022, EGL_ALPHA_SIZE_ = 0x3021, EGL_DEPTH_SIZE_ = 0x3025,
    EGL_SURFACE_TYPE_ = 0x3033, EGL_WINDOW_BIT_ = 0x0004, EGL_RENDERABLE_TYPE_ = 0x3040,
    EGL_OPENGL_ES3_BIT_ = 0x0040, EGL_CONTEXT_CLIENT_VERSION_ = 0x3098,
    EGL_OPENGL_ES_API_ = 0x30A0
};

// EGL 的这几个句柄/显示在规范里都是 NULL 常量
#define EGL_DEFAULT_DISPLAY_ ((void *)0)
#define EGL_NO_SURFACE_ ((void *)0)
#define EGL_NO_CONTEXT_ ((void *)0)

@interface MobiGLFW ()
// Split out so all UIKit work can be funnelled onto the main thread.
+ (BOOL)setupOnMain:(CGRect)frame scale:(CGFloat)scale;
@end

@implementation MobiGLFW

+ (void *)sym:(const char *)name {
    if (gNativeEGL) return MobiEglSymbol(name);
    return gEGLLib ? dlsym(gEGLLib, name) : NULL;
}

+ (BOOL)loadEGL {
    if (gEGLLib || gNativeEGL) return YES;
    // 1) built-in EAGL EGL: the only backend that matches GLCore, which is
    //    bound statically to the system OpenGLES framework.
    if (MobiEglIsNative()) {
        gNativeEGL = YES;
        NSLog(@"[MobiGLFW] EGL = built-in EAGL (system OpenGLES ES3)");
        return YES;
    }
    // 顺序：MobileGlues（支持 GL 3.x/4.x）→ ANGLE → 系统 GLES。
    // 这三个文件都从 Amethyst 的 Natives/resources/Frameworks 里拿，见 docs/AMETHYST-REUSE.md
    NSArray *cands = @[ @"@rpath/libmobileglues.dylib",
                       @"@rpath/libtinygl4angle.dylib",
                       @"/System/Library/Frameworks/OpenGLES.framework/OpenGLES" ];
    for (NSString *p in cands) {
        gEGLLib = dlopen(p.UTF8String, RTLD_NOW | RTLD_GLOBAL);
        if (gEGLLib) { NSLog(@"[MobiGLFW] EGL from %@", p); break; }
    }
    if (!gEGLLib) { NSLog(@"[MobiGLFW] 没有可用的 EGL 实现"); return NO; }
    return YES;
}

// Find the window that actually belongs to a UIWindowScene. Since iOS 13
// UIApplication.keyWindow is nil in scene-based apps, and a UIWindow created
// without a scene is never displayed (the classic "black screen, nothing
// happened" symptom).
static UIWindow *MobiHostWindow(void) {
    UIWindow *win = nil;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if (![sc isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)sc;
        for (UIWindow *w in ws.windows) {
            if (w.isKeyWindow) { win = w; break; }
        }
        if (win) break;
        if (ws.windows.count > 0) win = ws.windows.firstObject;
    }
    if (win) return win;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if (![sc isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)sc;
        UIWindow *w = [[UIWindow alloc] initWithWindowScene:ws];
        UIViewController *vc = [UIViewController new];
        vc.view.backgroundColor = UIColor.blackColor;
        w.rootViewController = vc;
        [w makeKeyAndVisible];
        return w;
    }
    // last resort: pre-iOS 13 path
    UIWindow *w = UIApplication.sharedApplication.keyWindow;
    if (!w) {
        w = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
        UIViewController *vc = [UIViewController new];
        w.rootViewController = vc;
        [w makeKeyAndVisible];
    }
    return w;
}

// All UIKit work happens on the main thread. Java calls this from the game
// thread (AppModel dispatches rt.start onto a global queue), and UIKit off the
// main queue is undefined behaviour.
+ (BOOL)startup:(CGRect)frame scale:(CGFloat)scale {
    __block BOOL ok = NO;
    if ([NSThread isMainThread]) {
        ok = [self setupOnMain:frame scale:scale];
    } else {
        dispatch_sync(dispatch_get_main_queue(), ^{
            ok = [self setupOnMain:frame scale:scale];
        });
    }
    return ok;
}

+ (BOOL)setupOnMain:(CGRect)frame scale:(CGFloat)scale {
    if (![self loadEGL]) return NO;

    UIWindow *win = MobiHostWindow();
    if (!win) { NSLog(@"[MobiGLFW] 找不到可用的 UIWindowScene"); return NO; }

    UIView *root = win.rootViewController.view;
    if (!root) root = win;

    // Retina: the launcher passes 1.0, the device is @2x/@3x. Use the screen.
    CGFloat nativeScale = win.screen.nativeScale;
    if (nativeScale <= 0) nativeScale = UIScreen.mainScreen.scale;
    if (nativeScale < scale) nativeScale = scale;

    CGRect use = frame;
    if (use.size.width <= 0 || use.size.height <= 0) use = root.bounds;

    gView = [[UIView alloc] initWithFrame:use];
    gView.backgroundColor = UIColor.blackColor;
    gView.multipleTouchEnabled = YES;
    gView.userInteractionEnabled = YES;
    gView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

    if (gNativeEGL) {
        CAEAGLLayer *l = [CAEAGLLayer layer];
        l.frame = gView.bounds;
        l.contentsScale = nativeScale;
        l.opaque = YES;
        l.drawableProperties = @{ kEAGLDrawablePropertyRetainedBacking: @NO,
                                  kEAGLDrawablePropertyColorFormat: kEAGLColorFormatRGBA8 };
        [gView.layer addSublayer:l];
        gLayer = l;
    } else {
        CAMetalLayer *l = [CAMetalLayer layer];
        l.frame = gView.bounds;
        l.contentsScale = nativeScale;
        l.pixelFormat = MTLPixelFormatBGRA8Unorm;
        [gView.layer addSublayer:l];
        gLayer = l;
    }
    [root addSubview:gView];

    gFBW = (int)lround(gView.bounds.size.width * nativeScale);
    gFBH = (int)lround(gView.bounds.size.height * nativeScale);

    PFN_eglGetDisplay pGetDisplay = (PFN_eglGetDisplay)[self sym:"eglGetDisplay"];
    PFN_eglInitialize pInit = (PFN_eglInitialize)[self sym:"eglInitialize"];
    PFN_eglChooseConfig pChoose = (PFN_eglChooseConfig)[self sym:"eglChooseConfig"];
    PFN_eglCreateWindowSurface pCreateSurface = (PFN_eglCreateWindowSurface)[self sym:"eglCreateWindowSurface"];
    PFN_eglCreateContext pCreateContext = (PFN_eglCreateContext)[self sym:"eglCreateContext"];
    PFN_eglBindAPI pBind = (PFN_eglBindAPI)[self sym:"eglBindAPI"];
    pMakeCurrent = (PFN_eglMakeCurrent)[self sym:"eglMakeCurrent"];
    pSwap = (PFN_eglSwapBuffers)[self sym:"eglSwapBuffers"];
    pGetProcAddress = (PFN_eglGetProcAddress)[self sym:"eglGetProcAddress"];
    if (!pGetDisplay || !pInit || !pChoose || !pCreateSurface || !pCreateContext || !pMakeCurrent || !pSwap) {
        NSLog(@"[MobiGLFW] EGL 符号不全");
        return NO;
    }

    gDisplay = pGetDisplay(EGL_DEFAULT_DISPLAY_);
    if (!gDisplay || !pInit(gDisplay, NULL, NULL)) { NSLog(@"[MobiGLFW] eglInitialize 失败"); return NO; }

    const int cfg[] = { EGL_RED_SIZE_, 8, EGL_GREEN_SIZE_, 8, EGL_BLUE_SIZE_, 8, EGL_ALPHA_SIZE_, 8,
                        EGL_DEPTH_SIZE_, 24, EGL_SURFACE_TYPE_, EGL_WINDOW_BIT_,
                        EGL_RENDERABLE_TYPE_, EGL_OPENGL_ES3_BIT_, EGL_NONE_ };
    int n = 0;
    if (!pChoose(gDisplay, cfg, &gConfig, 1, &n) || n < 1) { NSLog(@"[MobiGLFW] eglChooseConfig 失败"); return NO; }

    if (pBind) pBind(EGL_OPENGL_ES_API_);

    gSurface = pCreateSurface(gDisplay, gConfig, (__bridge void *)gLayer, NULL);
    if (!gSurface) { NSLog(@"[MobiGLFW] eglCreateWindowSurface 失败"); return NO; }

    const int ctxAttr[] = { EGL_CONTEXT_CLIENT_VERSION_, 3, EGL_NONE_ };
    gContext = pCreateContext(gDisplay, gConfig, NULL, ctxAttr);
    if (!gContext) { NSLog(@"[MobiGLFW] eglCreateContext 失败"); return NO; }

    pMakeCurrent(gDisplay, gSurface, gSurface, gContext);
    if (gNativeEGL) {
        int w = MobiEglSurfaceWidth(), h = MobiEglSurfaceHeight();
        if (w > 0 && h > 0) { gFBW = w; gFBH = h; }
        NSLog(@"[MobiGLFW] 上下文就绪（EAGL ES3，drawable %dx%d @%.2fx）", gFBW, gFBH, nativeScale);
    } else {
        NSLog(@"[MobiGLFW] 上下文就绪（外部 EGL）");
    }
    return YES;
}

+ (void)makeCurrent { if (pMakeCurrent) pMakeCurrent(gDisplay, gSurface, gSurface, gContext); }
+ (void)swap { if (pSwap) pSwap(gDisplay, gSurface); }
+ (void)poll { /* 事件泵留空：输入要接 UIKit 手势，见 docs */ }
+ (void)setSize:(CGSize)size {
    if (![NSThread isMainThread]) {
        dispatch_sync(dispatch_get_main_queue(), ^{ [self setSize:size]; });
        return;
    }
    gView.frame = CGRectMake(0, 0, size.width, size.height);
    gLayer.frame = gView.bounds;
    CGFloat sc = gLayer.contentsScale > 0 ? gLayer.contentsScale : 1.0;
    gFBW = (int)lround(size.width * sc);
    gFBH = (int)lround(size.height * sc);
    MobiEglRebind();
}
+ (CGSize)framebufferSize { return CGSizeMake(gFBW, gFBH); }

// Java 侧要的是标量，避免在 @Method 里弹结构体（RoboVM 对结构体返回值支持不稳）。
// 这三个是 Java GLFW.java 里 @Method(selector=...) 直接对上的名字，改名要两边一起改。
+ (BOOL)startWithWidth:(double)w height:(double)h scale:(double)scale {
    return [MobiGLFW startup:CGRectMake(0, 0, (CGFloat)w, (CGFloat)h) scale:(CGFloat)scale];
}
+ (double)framebufferWidth { return (double)gFBW; }
+ (double)framebufferHeight { return (double)gFBH; }
+ (void)setShouldClose:(BOOL)v { gShouldClose = v; }
+ (BOOL)shouldClose { return gShouldClose; }

+ (void *)procAddress:(const char *)name {
    if (pGetProcAddress) {
        void *p = pGetProcAddress(name);
        if (p) return p;
    }
    return dlsym(RTLD_DEFAULT, name);
}

+ (void)shutdown {
    if (![NSThread isMainThread]) {
        dispatch_sync(dispatch_get_main_queue(), ^{ [self shutdown]; });
        return;
    }
    if (gContext) { PFN_eglMakeCurrent mc = pMakeCurrent; if (mc) mc(gDisplay, EGL_NO_SURFACE_, EGL_NO_SURFACE_, EGL_NO_CONTEXT_); }
    gContext = gSurface = gConfig = NULL;
    [gView removeFromSuperview];
    gView = nil; gLayer = nil;
}


@end

// ---------------------------------------------------------------------------
// 纯 C 入口（备用路线）
//
// RoboVM 调 ObjC 用 `@Bridge(selector=...)`，调 C 符号用 `@Bridge` 的另一套注解在
// 不同版本里位置不一样（`org.robovm.objc.annotation.Bridge` vs `org.robovm.rt.bro.annotation.Bridge`）。
// 两条路都留着：Java 侧选哪条，这里都能满足。
// ---------------------------------------------------------------------------
int  MobiGLFWStart(double w, double h, double scale) {
    return [MobiGLFW startup:CGRectMake(0, 0, (CGFloat)w, (CGFloat)h) scale:(CGFloat)scale] ? 1 : 0;
}
void MobiGLFWMakeCurrent(void) { [MobiGLFW makeCurrent]; }
void MobiGLFWSwap(void)        { [MobiGLFW swap]; }
void MobiGLFWPoll(void)        { [MobiGLFW poll]; }
int  MobiGLFWShouldClose(void) { return [MobiGLFW shouldClose] ? 1 : 0; }
void MobiGLFWSetShouldClose(int v) { [MobiGLFW setShouldClose:v ? YES : NO]; }
void *MobiGLFWProcAddress(const char *name) { return [MobiGLFW procAddress:name]; }

// ---- 输入：Java 侧轮询接口（RoboVM 的 @Bridge 只会绑方法，弹结构体很别扭，
//      所以拆成 pop + 4 个 getter，都是原始类型）----
static MobiInputEvent gLastEvent;

@implementation MobiGLFW (Input)

+ (void)pushEventType:(int32_t)t a:(int32_t)a b:(int32_t)b x:(double)x y:(double)y {
    MobiInputPush(t, a, b, x, y);
}

+ (BOOL)popEvent {
    return MobiInputPop(&gLastEvent) ? YES : NO;
}
+ (int32_t)eventType { return gLastEvent.type; }
+ (int32_t)eventA    { return gLastEvent.a; }
+ (int32_t)eventB    { return gLastEvent.b; }
+ (double)eventX     { return gLastEvent.x; }
+ (double)eventY     { return gLastEvent.y; }
+ (void)resetInput   { MobiInputReset(); }

@end

// ---- 探针专用：验证 GL 真的能画、能读 ----

typedef void (*PFN_glClearColor)(float, float, float, float);
typedef void (*PFN_glClear)(unsigned);
typedef void (*PFN_glFinish)(void);
typedef const unsigned char *(*PFN_glGetString)(unsigned);

int MobiGLFWPaint(double r, double g, double b) {
    PFN_glClearColor clearColor = (PFN_glClearColor)[MobiGLFW procAddress:"glClearColor"];
    PFN_glClear clear = (PFN_glClear)[MobiGLFW procAddress:"glClear"];
    PFN_glFinish finish = (PFN_glFinish)[MobiGLFW procAddress:"glFinish"];
    if (!clearColor || !clear) return -1;
    clearColor((float)r, (float)g, (float)b, 1.0f);
    clear(0x4000 /* GL_COLOR_BUFFER_BIT */);
    if (finish) finish();
    [MobiGLFW swap];
    return 0;
}

// 0x1F01=GL_RENDERER, 0x1F02=GL_VERSION, 0x1F00=GL_VENDOR
const char *MobiGLFWGLInfo(int which) {
    PFN_glGetString get = (PFN_glGetString)[MobiGLFW procAddress:"glGetString"];
    if (!get) return "glGetString=NULL";
    const unsigned char *s = get((unsigned)which);
    return s ? (const char *)s : "(null)";
}

// ---------------------------------------------------------------------------
// 输入队列（触摸控件 / 外接键鼠 → 游戏）
//
// 布局：单生产者（UIKit / GameController，都在主线程）＋ 单消费者（游戏线程 poll）。
// 事件结构固定 32 字节，游戏侧用指针读，不用管跨语言结构体对齐的坑。
//
//   type: 0=键盘 1=鼠标键 2=光标 3=滚轮
//   a   : 键码 / 鼠标键号 / (光标)a=1 表示增量
//   b   : 1=按下 0=抬起
//   x,y : 像素坐标或增量
// ---------------------------------------------------------------------------
#define MOBI_INPUT_CAP 1024

static MobiInputEvent gInputQueue[MOBI_INPUT_CAP];
static volatile int32_t gInputHead = 0;   // 写
static volatile int32_t gInputTail = 0;   // 读
static pthread_mutex_t gInputLock = PTHREAD_MUTEX_INITIALIZER;

void MobiInputPush(int32_t type, int32_t a, int32_t b, double x, double y) {
    pthread_mutex_lock(&gInputLock);
    int32_t next = (gInputHead + 1) % MOBI_INPUT_CAP;
    if (next != gInputTail) {           // 满了就丢最旧的语义：直接丢新事件，别卡住 UI
        gInputQueue[gInputHead] = (MobiInputEvent){ type, a, b, x, y };
        gInputHead = next;
    }
    pthread_mutex_unlock(&gInputLock);
}

/// 取一个事件；返回 1 = 取到了，0 = 队列空
int MobiInputPop(MobiInputEvent *out) {
    int got = 0;
    pthread_mutex_lock(&gInputLock);
    if (gInputTail != gInputHead) {
        *out = gInputQueue[gInputTail];
        gInputTail = (gInputTail + 1) % MOBI_INPUT_CAP;
        got = 1;
    }
    pthread_mutex_unlock(&gInputLock);
    return got;
}

/// glfwGetKey 用：某个键现在按着没有。游戏侧自己维护也行，这里给个权威源
/// 说明：事件是串行的，按下/抬起顺序由队列保证，这里只做「最后一个状态」查询。
int MobiInputKeyIsDown(int32_t code) {
    int down = 0;
    pthread_mutex_lock(&gInputLock);
    int32_t i = gInputTail;
    while (i != gInputHead) {
        MobiInputEvent e = gInputQueue[i];
        if (e.type == 0 && e.a == code) down = e.b;
        i = (i + 1) % MOBI_INPUT_CAP;
    }
    pthread_mutex_unlock(&gInputLock);
    return down;
}

/// 清空队列（切版本 / 退出游戏时调，避免上一局的按键粘到下一局）
void MobiInputReset(void) {
    pthread_mutex_lock(&gInputLock);
    gInputHead = gInputTail = 0;
    pthread_mutex_unlock(&gInputLock);
}
