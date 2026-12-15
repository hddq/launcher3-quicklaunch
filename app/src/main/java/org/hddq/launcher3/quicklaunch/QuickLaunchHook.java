package org.hddq.launcher3.quicklaunch;

import android.content.Intent;
import android.util.Log;
import android.view.KeyEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.inputmethod.EditorInfo;
import android.widget.TextView;

import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.util.concurrent.atomic.AtomicBoolean;

import io.github.libxposed.api.XposedModule;

/**
 * LSPosed module (libxposed API 102) that hooks Launcher3's AllAppsSearchBarController
 * to launch the first visible app from search results when the user presses Enter.
 *
 * This replicates the behaviour from the LineageOS Gerrit patch:
 * https://review.lineageos.org/c/LineageOS/android_packages_apps_Launcher3/+/489879
 */
public class QuickLaunchHook extends XposedModule {

    private static final String TAG = "QuickLaunch";
    private static final String TARGET_PACKAGE = "com.android.launcher3";
    private static final String CONTROLLER_CLASS =
            "com.android.launcher3.allapps.search.AllAppsSearchBarController";

    private final AtomicBoolean hooked = new AtomicBoolean(false);

    @Override
    public void onModuleLoaded(ModuleLoadedParam param) {
        log(
                Log.INFO,
                TAG,
                "Loaded in " + param.getProcessName()
                        + " on " + getFrameworkName()
                        + "(" + getFrameworkVersionCode() + ")"
                        + " API " + getApiVersion()
        );
    }

    @Override
    public void onPackageReady(PackageReadyParam param) {
        if (!param.isFirstPackage() || !TARGET_PACKAGE.equals(param.getPackageName())) {
            return;
        }
        if (!hooked.compareAndSet(false, true)) {
            return;
        }

        try {
            hookSearchBarController(param.getClassLoader());
        } catch (Throwable t) {
            log(Log.ERROR, TAG, "Failed to hook AllAppsSearchBarController", t);
        }
    }

    private void hookSearchBarController(ClassLoader classLoader) throws Throwable {
        Class<?> controllerClass = Class.forName(CONTROLLER_CLASS, false, classLoader);
        Method onEditorAction = findMethod(
                controllerClass,
                "onEditorAction",
                TextView.class, int.class, KeyEvent.class
        );

        hook(onEditorAction).intercept(chain -> {
            Object result = chain.proceed();
            // Only act when the original method returned false (didn't handle it)
            if (result instanceof Boolean && (Boolean) result) {
                return result;
            }

            int actionId = (int) chain.getArg(1);
            KeyEvent event = (KeyEvent) chain.getArg(2);

            boolean isSearchAction = (actionId == EditorInfo.IME_ACTION_SEARCH);
            boolean isEnterKey = (event != null
                    && event.getKeyCode() == KeyEvent.KEYCODE_ENTER
                    && event.getAction() == KeyEvent.ACTION_DOWN);

            if (!isSearchAction && !isEnterKey) {
                return result;
            }

            try {
                Object controller = chain.getThisObject();
                if (controller != null && launchFirstSearchResult(controller)) {
                    return true;
                }
            } catch (Throwable t) {
                log(Log.ERROR, TAG, "Error launching first search result", t);
            }
            return result;
        });

        log(Log.INFO, TAG, "Hooked " + CONTROLLER_CLASS + ".onEditorAction()");
    }

    private boolean launchFirstSearchResult(Object controller) throws Throwable {
        Object mLauncher = getFieldValue(controller, "mLauncher");
        if (mLauncher == null) {
            return false;
        }

        Object appsView = invokeMethod(mLauncher, "getAppsView");
        if (appsView == null) {
            return false;
        }

        Object searchRv = invokeMethod(appsView, "getSearchRecyclerView");
        if (!(searchRv instanceof ViewGroup)) {
            return false;
        }

        ViewGroup rv = (ViewGroup) searchRv;
        if (rv.getChildCount() == 0) {
            return false;
        }

        View targetView = findFirstAppIcon(rv);
        if (targetView != null) {
            Object tag = targetView.getTag();
            Intent intent = getIntentFromItemInfo(tag);
            if (intent != null) {
                Object launched = invokeMethod(
                        mLauncher, "startActivitySafely",
                        targetView, intent, tag
                );
                if (launched != null) {
                    log(Log.INFO, TAG, "Launched first search result");
                    return true;
                }
            }
        }
        return false;
    }

    private View findFirstAppIcon(ViewGroup parent) {
        for (int i = 0; i < parent.getChildCount(); i++) {
            View child = parent.getChildAt(i);
            if (child == null) {
                continue;
            }

            Object tag = child.getTag();
            if (tag != null && isItemInfo(tag)) {
                Intent intent = getIntentFromItemInfo(tag);
                if (intent != null && intent.getComponent() != null) {
                    return child;
                }
            }

            if (child instanceof ViewGroup) {
                View found = findFirstAppIcon((ViewGroup) child);
                if (found != null) {
                    return found;
                }
            }
        }
        return null;
    }

    private Intent getIntentFromItemInfo(Object tag) {
        if (tag == null) {
            return null;
        }
        try {
            Object intent = invokeMethod(tag, "getIntent");
            if (intent instanceof Intent) {
                return (Intent) intent;
            }
        } catch (Throwable ignored) {
            // Fall back to direct field access
        }
        try {
            Object intent = getFieldValue(tag, "intent");
            if (intent instanceof Intent) {
                return (Intent) intent;
            }
        } catch (Throwable ignored) {
            // Ignore
        }
        return null;
    }

    private static boolean isItemInfo(Object obj) {
        Class<?> cls = obj.getClass();
        while (cls != null) {
            if (cls.getName().endsWith(".ItemInfo")) {
                return true;
            }
            cls = cls.getSuperclass();
        }
        return false;
    }

    private static Method findMethod(Class<?> clazz, String name, Class<?>... paramTypes)
            throws NoSuchMethodException {
        for (Class<?> cls = clazz; cls != null; cls = cls.getSuperclass()) {
            try {
                Method method = cls.getDeclaredMethod(name, paramTypes);
                method.setAccessible(true);
                return method;
            } catch (NoSuchMethodException ignored) {
                // Continue walking superclass hierarchy
            }
        }
        throw new NoSuchMethodException(clazz.getName() + "." + name);
    }

    private static Object getFieldValue(Object target, String fieldName)
            throws NoSuchFieldException, IllegalAccessException {
        for (Class<?> cls = target.getClass(); cls != null; cls = cls.getSuperclass()) {
            try {
                Field field = cls.getDeclaredField(fieldName);
                field.setAccessible(true);
                return field.get(target);
            } catch (NoSuchFieldException ignored) {
                // Continue walking superclass hierarchy
            }
        }
        throw new NoSuchFieldException(target.getClass().getName() + "." + fieldName);
    }

    private static Object invokeMethod(Object target, String methodName, Object... args)
            throws Throwable {
        for (Class<?> cls = target.getClass(); cls != null; cls = cls.getSuperclass()) {
            for (Method method : cls.getDeclaredMethods()) {
                if (method.getName().equals(methodName) && matchesParameters(method.getParameterTypes(), args)) {
                    method.setAccessible(true);
                    return method.invoke(target, args);
                }
            }
        }
        for (Method method : target.getClass().getMethods()) {
            if (method.getName().equals(methodName) && matchesParameters(method.getParameterTypes(), args)) {
                method.setAccessible(true);
                return method.invoke(target, args);
            }
        }
        throw new NoSuchMethodException(target.getClass().getName() + "." + methodName);
    }

    private static boolean matchesParameters(Class<?>[] paramTypes, Object[] args) {
        if (paramTypes.length != args.length) {
            return false;
        }
        for (int i = 0; i < paramTypes.length; i++) {
            Object arg = args[i];
            if (arg == null) {
                if (paramTypes[i].isPrimitive()) {
                    return false;
                }
            } else if (!isAssignable(paramTypes[i], arg.getClass())) {
                return false;
            }
        }
        return true;
    }

    private static boolean isAssignable(Class<?> paramType, Class<?> argClass) {
        if (paramType.isAssignableFrom(argClass)) {
            return true;
        }
        if (paramType.isPrimitive()) {
            return (paramType == boolean.class && argClass == Boolean.class)
                    || (paramType == int.class && argClass == Integer.class)
                    || (paramType == long.class && argClass == Long.class)
                    || (paramType == float.class && argClass == Float.class)
                    || (paramType == double.class && argClass == Double.class)
                    || (paramType == byte.class && argClass == Byte.class)
                    || (paramType == short.class && argClass == Short.class)
                    || (paramType == char.class && argClass == Character.class);
        }
        return false;
    }
}
