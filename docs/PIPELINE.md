# 流水线：JvmDowngrader + MobiVM AOT（全部结论都是实测出来的）

测试条件：真 `1.21.4` client.jar（8857 个类，全 65）+ 官方 113 个依赖，Linux + JDK 21 + JvmDowngrader 2.0.1。

## 三条纠正（原来的写法是错的）

1. **终点是 52，不是 21。** MobiVM 编译器只吃 ≤52（Java 8）类文件；1.21.x 字节码本来就是 65，停在 65 编不了。
   「Java 21」指的是 *API 表面*，不是类文件版本。
2. **依赖也要降。** 113 个依赖里 **78 个**高于 52（datafixerupper / authlib / logging 是 61，lwjgl 是 60，jtracy 是 65）。
   只降 client.jar，产物在 Java 8 上会挂 2500+ 个类。所以脚本改成「全量降级」。
3. **`-a` 别传。** 传 `-a jvmdowngrader-java-api…jar` 会让工具自己的 `ServiceLoader` 读到被覆盖的 provider，
   直接 `NoClassDefFoundError: org/objectweb/asm/tree/AbstractInsnNode`。不传就正常。

## 真实 CLI

```bash
# 降级（输入用 -t，-c 在子命令前，classpath 用可重复的 -cp）
java -jar jvmdowngrader-all.jar -c 52 downgrade -t in.jar out.jar -cp a.jar -cp b.jar

# shade（-p 是前缀，避免和游戏自己的包撞名）
java -jar jvmdowngrader-all.jar -c 52 shade -p mobilite -t in.jar out.jar
```

关于 `jvmdowngrader-java-api`：这个 artifact 里装的是 **jvmdg 自己的桩类**（`xyz/wagyourtail/jvmdg/stub/...`），
不是 JDK 的 `java.*`。它在 `-c 52 shade` 时被内联进你的 jar，前缀改成 `mobilite/`。

⚠️ 一个坑：shade 只重写主 jar 里的引用，**桩类之间互相的引用仍是 `xyz/…`**（实测残留 18 处）。
所以还要额外放一份**无前缀、已降到 52** 的桩包；否则撞上异常/工具路径就是 `NoClassDefFoundError`。
`downgrade-all.sh` 已经自动做这一步。

## 三个脚本（已端到端跑通）

```bash
# 1) 客户端 + 全部依赖一起降级 + shade
JVD_JAR=~/.tools/jvmdowngrader-all.jar API_JAR=pipeline/out/api-down52.jar \
  ./pipeline/scripts/downgrade-all.sh client.jar libs/ out-dir/ 52
#   → out-dir/client-shaded.jar + out-dir/libs/*.jar（全 ≤52）+ 无前缀桩包

# 2) 字节码闸门：用真 JRE 8 的 verifier 逐个类加载
JRE8_HOME=/path/to/jre8 ./pipeline/verify/verify.sh out-dir/

# 3) AOT（只能在 macOS 上）
cd pipeline/version-build && ./gradlew tasks
```

## 实测数据

| 项目 | 结果 |
|---|---|
| 客户端降级 | 8857 类 → 全 52，零警告 |
| 依赖降级 | 78/113 需要降，全部成功 |
| shade 后 | 8956 类（8857 + 99 个桩类），全 52，`mobilite/` 引用 2652 处 |
| JRE 8 `-Xverify:all` | **ok=8956，fail=0** |
| 桩类内部残留 `xyz/…` 引用 | 18 处 → 靠无前缀桩包兜住 |
| `typeSwitch` indy | 0 处（1.21.4 没用，之前的担心不成立） |
| `java.lang.Record` 引用 | 0 处（已被降到 `J_L_Record` 桩，1128 处调用） |

## 下一步（本环境做不了的）

- **MobiVM 编译**：只能 macOS + Xcode。`pipeline/version-build` 目前只编一个桩入口。
- **运行时缺口**：`docs/JAVA21-GAP.md` 给了实测的 195 个缺失类清单（AWT/Swing 95 个是 P0）。
- 缺桩补完后，才能谈「进世界」；再往后是 LWJGL→Metal 桥。

## 失败分类

1. 降级报错 → 缺 classpath 或工具不认新语法
2. `-Xverify:all` 挂 → 真字节码问题（本次为 0，说明降级器是干净的）
3. AOT 编译报「找不到类」 → 桩包没覆盖（对照 `gap-list-1.21.4.txt`）
4. 编译过、启动即退 → `forceLinkClasses` 漏反射点
5. 进 main 但没画面 → LWJGL/GL 桥没接
