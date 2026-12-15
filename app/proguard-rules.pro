-dontwarn io.github.libxposed.annotation.**
-adaptresourcefilecontents META-INF/xposed/java_init.list
-keep,allowoptimization class org.hddq.launcher3.quicklaunch.QuickLaunchHook {
    <init>();
}
