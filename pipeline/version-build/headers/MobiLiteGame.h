#import <Foundation/Foundation.h>

/// 与 Java 侧 @CustomClass("MobiLiteGame") 一一对应。
/// Swift 壳实际走的是 NSClassFromString + performSelector，不 import 也能调；
/// 这个头只是给「想静态调用」的场景和给人看的契约说明。
@interface MobiLiteGame : NSObject

/// 收一个 JSON 字符串（GameLaunchConfig），阻塞跑完整局，返回 NSNumber（0 = 正常退出）。
+ (NSNumber *)startWithConfig:(NSString *)json;

@end
