#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

/**
 * 从 Amethyst（Pojav 的 iOS 分支）借鉴来的窗口/上下文层，改写成「不依赖 JVM/JNI」的 C 接口，
 * 这样才能被 MobiVM 的 AOT 产物直接调用。
 *
 * 原始实现：Natives/ctxbridges/gl_bridge.m + Natives/egl_bridge.m
 * 它们靠 dlopen("@rpath/libtinygl4angle.dylib") 取 EGL 符号，surface 用
 * SurfaceViewController.surface.layer（CAMetalLayer），上下文要 EGL_CONTEXT_CLIENT_VERSION=3。
 */
@interface MobiGLFW : NSObject
+ (BOOL)startup:(CGRect)frame scale:(CGFloat)scale;
+ (void)shutdown;
+ (void)makeCurrent;
+ (void)swap;
+ (void)poll;
+ (void)setSize:(CGSize)size;
+ (CGSize)framebufferSize;
+ (void)setShouldClose:(BOOL)v;
+ (BOOL)shouldClose;
+ (void *)procAddress:(const char *)name;
@end
