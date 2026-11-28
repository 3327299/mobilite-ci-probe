#import "GLFWIos.h"
#import <OpenGLES/EAGL.h>
#import <QuartzCore/QuartzCore.h>
#include <dlfcn.h>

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
static CAMetalLayer *gLayer;
static UIView *gView;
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

@implementation MobiGLFW

+ (void *)sym:(const char *)name { return gEGLLib ? dlsym(gEGLLib, name) : NULL; }

+ (BOOL)loadEGL {
    if (gEGLLib) return YES;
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

+ (BOOL)startup:(CGRect)frame scale:(CGFloat)scale {
    if (![self loadEGL]) return NO;

    UIWindow *win = UIApplication.sharedApplication.keyWindow;
    if (!win) {
        // 无 storyboard 的启动器：自己造一个窗口
        win = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
        UIViewController *vc = [UIViewController new];
        win.rootViewController = vc;
        [win makeKeyAndVisible];
    }

    gView = [[UIView alloc] initWithFrame:frame];
    gView.backgroundColor = UIColor.blackColor;
    gLayer = [CAMetalLayer layer];
    gLayer.frame = gView.bounds;
    gLayer.contentsScale = scale;
    [gView.layer addSublayer:gLayer];
    [win.rootViewController.view addSubview:gView];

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
    NSLog(@"[MobiGLFW] 上下文就绪");
    return YES;
}

+ (void)makeCurrent { if (pMakeCurrent) pMakeCurrent(gDisplay, gSurface, gSurface, gContext); }
+ (void)swap { if (pSwap) pSwap(gDisplay, gSurface); }
+ (void)poll { /* 事件泵留空：输入要接 UIKit 手势，见 docs */ }
+ (void)setSize:(CGSize)size { gLayer.frame = CGRectMake(0, 0, size.width, size.height); }
+ (CGSize)framebufferSize { return gLayer.drawableSize; }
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
