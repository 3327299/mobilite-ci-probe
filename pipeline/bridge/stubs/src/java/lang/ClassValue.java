package java.lang;

import java.util.Map;
import java.util.WeakHashMap;

/**
 * MobiVM 的 robovm-rt 3.0.1 里没有 java.lang.ClassValue，而 DataFixerUpper 会用。
 * 这里给一个真实现（不是空桩）：弱引用表 + computeValue 缓存。
 *
 * 注意：javac --release 8 允许编 java.* 包，已实测。
 */
public class ClassValue<T> {

    private final Map<Class<?>, Object> map = new WeakHashMap<Class<?>, Object>();
    private static final Object NULL = new Object();

    protected T computeValue(Class<?> type) {
        return null;
    }

    @SuppressWarnings("unchecked")
    public T get(Class<?> type) {
        synchronized (map) {
            Object v = map.get(type);
            if (v == null) {
                T computed = computeValue(type);
                map.put(type, computed == null ? NULL : computed);
                return computed;
            }
            return v == NULL ? null : (T) v;
        }
    }

    public void remove(Class<?> type) {
        synchronized (map) {
            map.remove(type);
        }
    }
}
