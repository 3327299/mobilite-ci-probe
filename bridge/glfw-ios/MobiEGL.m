//
//  MobiEGL.m - a minimal EGL 1.4 implementation on top of EAGL.
//
//  Why this exists:
//    iOS has no libEGL and the system OpenGLES.framework exports no egl* symbols.
//    GLFWIos.m used to dlopen MobileGlues / ANGLE and fall through to OpenGLES,
//    which always ended in "EGL symbols missing". Shipping ANGLE is not an option
//    here: our GL bridge (org.lwjgl.opengl.GLCore) is bound statically to the
//    system OpenGLES framework, so the context and the calls must come from the
//    same implementation. This file keeps everything on system OpenGLES.
//
//  What it supports:
//    eglGetDisplay / eglInitialize / eglChooseConfig / eglCreateWindowSurface /
//    eglCreateContext / eglMakeCurrent / eglMakeContextCurrent-ish (ignored) /
//    eglSwapBuffers / eglGetProcAddress / eglBindAPI / eglSwapInterval /
//    eglQueryString / eglGetError / eglDestroy* / eglTerminate / eglReleaseThread
//
//  Limits (on purpose):
//    - one display, one config, one context, one surface (a launcher runs one game)
//    - no MSAA, no pbuffer, no share contexts, no EGL_KHR_* extensions
//    - the drawable is a CAEAGLLayer; color is RGBA8, depth/stencil 24/8
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <OpenGLES/EAGL.h>
#import <OpenGLES/EAGLDrawable.h>
#import <OpenGLES/ES3/gl.h>
#import <OpenGLES/ES3/glext.h>
#include <string.h>
#include <dlfcn.h>
#ifndef RTLD_DEFAULT
#define RTLD_DEFAULT ((void *) -2)
#endif

// EGL constants we care about (values from the EGL 1.4 spec)
enum {
    EGL_SUCCESS_ = 0x3000,
    EGL_NOT_INITIALIZED_ = 0x3001,
    EGL_BAD_ACCESS_ = 0x3002,
    EGL_BAD_ALLOC_ = 0x3003,
    EGL_BAD_ATTRIBUTE_ = 0x3004,
    EGL_BAD_CONFIG_ = 0x3005,
    EGL_BAD_CONTEXT_ = 0x3006,
    EGL_BAD_DISPLAY_ = 0x3008,
    EGL_BAD_SURFACE_ = 0x300D,
    EGL_BAD_PARAMETER_ = 0x300C,
    EGL_BAD_MATCH_ = 0x3009,
    EGL_NONE_ = 0x3038,
    EGL_CONTEXT_CLIENT_VERSION_ = 0x3098,
    EGL_OPENGL_ES_API_ = 0x30A0,
    EGL_VENDOR_ = 0x3053,
    EGL_VERSION_ = 0x3054,
    EGL_CLIENT_APIS_ = 0x3055
};

typedef int EGLint;
typedef unsigned EGLBoolean;
typedef unsigned EGLenum;

typedef struct { int inited; } MobiDisplay;
typedef struct { int red, green, blue, alpha, depth, stencil; } MobiConfig;
typedef struct {
    int width, height;
    unsigned colorRB, depthRB;
    int hasDepth;
} MobiSurface;
typedef struct { int clientVersion; } MobiContext;

static MobiDisplay gDisplay;
static MobiConfig gConfig;
static MobiSurface gSurface;
static MobiContext gContext;

// Objective-C objects live in globals, not in the structs: structs cannot hold
// strong references under ARC, and we only ever need one of each anyway.
static EAGLContext *gEAGL = nil;
static CAEAGLLayer *gDrawable = nil;
static EGLint gLastError = EGL_SUCCESS_;

static BOOL ensureContext(void) {
    if (gEAGL != nil) return YES;
    gEAGL = [[EAGLContext alloc] initWithAPI:kEAGLRenderingAPIOpenGLES3];
    if (gEAGL == nil) {
        gEAGL = [[EAGLContext alloc] initWithAPI:kEAGLRenderingAPIOpenGLES2];
    }
    if (gEAGL == nil) {
        gLastError = EGL_BAD_ALLOC_;
        return NO;
    }
    [EAGLContext setCurrentContext:gEAGL];
    return YES;
}

// Rebuild the framebuffer for the current drawable. Called on surface creation
// and whenever the layer geometry changed.
static BOOL bindDrawable(void) {
    if (!ensureContext() || gDrawable == nil) return NO;
    if ([EAGLContext currentContext] != gEAGL) [EAGLContext setCurrentContext:gEAGL];

    if (gSurface.colorRB != 0) { glDeleteRenderbuffers(1, &gSurface.colorRB); gSurface.colorRB = 0; }
    if (gSurface.depthRB != 0) { glDeleteRenderbuffers(1, &gSurface.depthRB); gSurface.depthRB = 0; }

    glGenRenderbuffers(1, &gSurface.colorRB);
    glBindRenderbuffer(GL_RENDERBUFFER, gSurface.colorRB);
    // allocates the actual drawable storage backed by the CAEAGLLayer
    if (![gEAGL renderbufferStorage:GL_RENDERBUFFER fromDrawable:gDrawable]) {
        gLastError = EGL_BAD_ALLOC_;
        return NO;
    }
    GLint w = 0, h = 0;
    glGetRenderbufferParameteriv(GL_RENDERBUFFER, GL_RENDERBUFFER_WIDTH, &w);
    glGetRenderbufferParameteriv(GL_RENDERBUFFER, GL_RENDERBUFFER_HEIGHT, &h);
    gSurface.width = (int)w;
    gSurface.height = (int)h;

    gSurface.hasDepth = 0;
    if (gConfig.depth > 0 && w > 0 && h > 0) {
        glGenRenderbuffers(1, &gSurface.depthRB);
        glBindRenderbuffer(GL_RENDERBUFFER, gSurface.depthRB);
        glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH24_STENCIL8, w, h);
        gSurface.hasDepth = 1;
        glBindRenderbuffer(GL_RENDERBUFFER, gSurface.colorRB);
    }

    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, gSurface.colorRB);
    if (gSurface.hasDepth) {
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, gSurface.depthRB);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_STENCIL_ATTACHMENT, GL_RENDERBUFFER, gSurface.depthRB);
    }
    GLenum st = glCheckFramebufferStatus(GL_FRAMEBUFFER);
    if (st != GL_FRAMEBUFFER_COMPLETE) {
        gLastError = EGL_BAD_ALLOC_;
        return NO;
    }
    glViewport(0, 0, (GLsizei)w, (GLsizei)h);
    gLastError = EGL_SUCCESS_;
    return YES;
}

#pragma mark - public helpers used by GLFWIos.m

int MobiEglIsNative(void) { return 1; }

// Symbol table for the glue code. Using a table instead of dlsym(RTLD_DEFAULT)
// keeps this independent of how the app binary is linked (no -export_dynamic).
void *MobiEglSymbol(const char *name);

int MobiEglSurfaceWidth(void) { return gSurface.width; }
int MobiEglSurfaceHeight(void) { return gSurface.height; }
void MobiEglRebind(void) { bindDrawable(); }

#pragma mark - EGL entry points

void *eglGetDisplay(void *nativeDisplay) {
    (void)nativeDisplay;
    gLastError = EGL_SUCCESS_;
    gDisplay.inited = 0;
    return &gDisplay;
}

EGLBoolean eglInitialize(void *dpy, EGLint *major, EGLint *minor) {
    if (dpy == NULL) { gLastError = EGL_BAD_DISPLAY_; return 0; }
    gDisplay.inited = 1;
    if (major) *major = 1;
    if (minor) *minor = 4;
    gLastError = EGL_SUCCESS_;
    return 1;
}

EGLBoolean eglTerminate(void *dpy) {
    (void)dpy;
    gDisplay.inited = 0;
    return 1;
}

EGLBoolean eglChooseConfig(void *dpy, const EGLint *attribs, void **configs,
                           EGLint configSize, EGLint *numConfigs) {
    (void)dpy; (void)attribs;
    int red = 8, green = 8, blue = 8, alpha = 8, depth = 24, stencil = 8;
    // walk the attribute list only to pick up depth; the rest is fixed by EAGL
    if (attribs) {
        for (const EGLint *a = attribs; a[0] != EGL_NONE_; a += 2) {
            switch (a[0]) {
                case 0x3024: red = a[1]; break;
                case 0x3023: green = a[1]; break;
                case 0x3022: blue = a[1]; break;
                case 0x3021: alpha = a[1]; break;
                case 0x3025: depth = a[1]; break;
                case 0x3026: stencil = a[1]; break;
                default: break;
            }
        }
    }
    gConfig.red = red; gConfig.green = green; gConfig.blue = blue; gConfig.alpha = alpha;
    gConfig.depth = depth > 0 ? 24 : 0;
    gConfig.stencil = stencil > 0 ? 8 : 0;
    if (configs && configSize > 0) configs[0] = &gConfig;
    if (numConfigs) *numConfigs = 1;
    gLastError = EGL_SUCCESS_;
    return 1;
}

EGLBoolean eglGetConfigAttrib(void *dpy, void *cfg, EGLint attribute, EGLint *value) {
    (void)dpy; (void)cfg;
    if (value == NULL) { gLastError = EGL_BAD_PARAMETER_; return 0; }
    switch (attribute) {
        case 0x3024: *value = gConfig.red; break;
        case 0x3023: *value = gConfig.green; break;
        case 0x3022: *value = gConfig.blue; break;
        case 0x3021: *value = gConfig.alpha; break;
        case 0x3025: *value = gConfig.depth; break;
        case 0x3026: *value = gConfig.stencil; break;
        default: *value = 0; break;
    }
    return 1;
}

void *eglCreateWindowSurface(void *dpy, void *cfg, void *nativeWindow, const EGLint *attribs) {
    (void)dpy; (void)cfg; (void)attribs;
    if (nativeWindow == NULL) { gLastError = EGL_BAD_SURFACE_; return NULL; }
    if (!ensureContext()) return NULL;          // EGLContext must exist before the drawable
    gDrawable = (__bridge CAEAGLLayer *)nativeWindow;
    if (!bindDrawable()) { gDrawable = nil; return NULL; }
    return &gSurface;
}

EGLBoolean eglDestroySurface(void *dpy, void *surf) {
    (void)dpy; (void)surf;
    if (gSurface.colorRB) { glDeleteRenderbuffers(1, &gSurface.colorRB); gSurface.colorRB = 0; }
    if (gSurface.depthRB) { glDeleteRenderbuffers(1, &gSurface.depthRB); gSurface.depthRB = 0; }
    gDrawable = nil;
    gSurface.width = gSurface.height = 0;
    return 1;
}

void *eglCreateContext(void *dpy, void *cfg, void *share, const EGLint *attribs) {
    (void)dpy; (void)cfg; (void)share;
    int version = 3;
    if (attribs) {
        for (const EGLint *a = attribs; a[0] != EGL_NONE_; a += 2) {
            if (a[0] == EGL_CONTEXT_CLIENT_VERSION_) version = a[1];
        }
    }
    if (!ensureContext()) return NULL;
    gContext.clientVersion = version;
    [EAGLContext setCurrentContext:gEAGL];
    if (gDrawable != nil) bindDrawable();
    return &gContext;
}

EGLBoolean eglDestroyContext(void *dpy, void *ctx) {
    (void)dpy; (void)ctx;
    [EAGLContext setCurrentContext:nil];
    gEAGL = nil;
    return 1;
}

EGLBoolean eglMakeCurrent(void *dpy, void *draw, void *read, void *ctx) {
    (void)dpy; (void)read;
    if (ctx == NULL) {
        [EAGLContext setCurrentContext:nil];
        return 1;
    }
    if (gEAGL == nil) { gLastError = EGL_BAD_CONTEXT_; return 0; }
    if ([EAGLContext currentContext] != gEAGL) [EAGLContext setCurrentContext:gEAGL];
    if (draw != NULL && (draw != &gSurface)) { gLastError = EGL_BAD_SURFACE_; return 0; }
    if (gDrawable != nil && gSurface.colorRB == 0) bindDrawable();
    return 1;
}

EGLBoolean eglSwapBuffers(void *dpy, void *surf) {
    (void)dpy; (void)surf;
    if (gEAGL == nil || gSurface.colorRB == 0) { gLastError = EGL_BAD_SURFACE_; return 0; }
    if ([EAGLContext currentContext] != gEAGL) [EAGLContext setCurrentContext:gEAGL];
    glBindRenderbuffer(GL_RENDERBUFFER, gSurface.colorRB);
    BOOL ok = [gEAGL presentRenderbuffer:GL_RENDERBUFFER];
    gLastError = ok ? EGL_SUCCESS_ : EGL_BAD_SURFACE_;
    return ok ? 1 : 0;
}

void *eglGetProcAddress(const char *name) {
    if (name == NULL) return NULL;
    return dlsym(RTLD_DEFAULT, name);       // OpenGLES symbols, linked normally
}

EGLBoolean eglBindAPI(EGLenum api) {
    if (api == EGL_OPENGL_ES_API_) { gLastError = EGL_SUCCESS_; return 1; }
    gLastError = EGL_BAD_PARAMETER_;
    return 0;
}

EGLBoolean eglBindTexImage(void *dpy, void *surface, EGLint buffer) {
    (void)dpy; (void)surface; (void)buffer;
    return 1;
}

EGLBoolean eglReleaseTexImage(void *dpy, void *surface, EGLint buffer) {
    (void)dpy; (void)surface; (void)buffer;
    return 1;
}

EGLBoolean eglSwapInterval(void *dpy, EGLint interval) {
    (void)dpy; (void)interval;
    return 1;
}

EGLBoolean eglWaitGL(void) { glFlush(); return 1; }
EGLBoolean eglWaitClient(void) { glFinish(); return 1; }

EGLBoolean eglReleaseThread(void) {
    [EAGLContext setCurrentContext:nil];
    return 1;
}

EGLint eglGetError(void) {
    EGLint e = gLastError;
    gLastError = EGL_SUCCESS_;
    return e;
}

const char *eglQueryString(void *dpy, EGLint name) {
    (void)dpy;
    switch (name) {
        case EGL_VENDOR_: return "MobiLite (EAGL)";
        case EGL_VERSION_: return "1.4 MobiLite-EAGL";
        case EGL_CLIENT_APIS_: return "OpenGL_ES";
        default: return "";
    }
}

#pragma mark - symbol table

void *MobiEglSymbol(const char *name) {
    if (name == NULL) return NULL;
    #define S(n) if (strcmp(name, #n) == 0) return (void *)(void (*)(void))n
    S(eglGetDisplay);
    S(eglInitialize);
    S(eglTerminate);
    S(eglChooseConfig);
    S(eglGetConfigAttrib);
    S(eglCreateWindowSurface);
    S(eglDestroySurface);
    S(eglCreateContext);
    S(eglDestroyContext);
    S(eglMakeCurrent);
    S(eglSwapBuffers);
    S(eglGetProcAddress);
    S(eglBindAPI);
    S(eglSwapInterval);
    S(eglWaitGL);
    S(eglWaitClient);
    S(eglReleaseThread);
    S(eglGetError);
    S(eglQueryString);
    #undef S
    return NULL;
}
