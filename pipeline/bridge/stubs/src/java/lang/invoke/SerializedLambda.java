package java.lang.invoke;

import java.io.Serializable;

/**
 * robovm-rt 里没有 SerializedLambda。只有「可序列化 lambda」的 writeReplace 会用到它，
 * MC 里极少见 —— 所以给的是**只保证能加载/能构造**的桩：
 * 反序列化回 lambda 的过程（readResolve）需要真正的 implMethod 查找，AOT 下做不到，
 * 这里直接抛，让问题在早期暴露而不是静默错乱。
 */
public final class SerializedLambda implements Serializable {

    private static final long serialVersionUID = 8025925345765570181L;

    private final Class<?> capturingClass;
    private final String functionalInterfaceClass;
    private final String functionalInterfaceMethodName;
    private final String functionalInterfaceMethodSignature;
    private final String implClass;
    private final String implMethodName;
    private final String implMethodSignature;
    private final int implMethodKind;
    private final String instantiatedMethodType;
    private final Object[] capturedArgs;

    public SerializedLambda(Class<?> capturingClass,
                            String functionalInterfaceClass,
                            String functionalInterfaceMethodName,
                            String functionalInterfaceMethodSignature,
                            int implMethodKind,
                            String implClass,
                            String implMethodName,
                            String implMethodSignature,
                            String instantiatedMethodType,
                            Object[] capturedArgs) {
        this.capturingClass = capturingClass;
        this.functionalInterfaceClass = functionalInterfaceClass;
        this.functionalInterfaceMethodName = functionalInterfaceMethodName;
        this.functionalInterfaceMethodSignature = functionalInterfaceMethodSignature;
        this.implMethodKind = implMethodKind;
        this.implClass = implClass;
        this.implMethodName = implMethodName;
        this.implMethodSignature = implMethodSignature;
        this.instantiatedMethodType = instantiatedMethodType;
        this.capturedArgs = capturedArgs;
    }

    public Class<?> getCapturingClass() { return capturingClass; }
    public String getFunctionalInterfaceClass() { return functionalInterfaceClass; }
    public String getFunctionalInterfaceMethodName() { return functionalInterfaceMethodName; }
    public String getFunctionalInterfaceMethodSignature() { return functionalInterfaceMethodSignature; }
    public String getImplClass() { return implClass; }
    public String getImplMethodName() { return implMethodName; }
    public String getImplMethodSignature() { return implMethodSignature; }
    public int getImplMethodKind() { return implMethodKind; }
    public String getInstantiatedMethodType() { return instantiatedMethodType; }
    public int getCapturedArgCount() { return capturedArgs.length; }
    public Object getCapturedArg(int i) { return capturedArgs[i]; }

    public Object readResolve() {
        throw new UnsupportedOperationException(
                "SerializedLambda.readResolve: AOT 环境无法恢复 lambda，需要为这个接口写一个真实现");
    }
}
