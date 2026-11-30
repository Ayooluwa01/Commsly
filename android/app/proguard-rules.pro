# R8 rules for release builds.

# shared_preferences_android calls its Kotlin API by name over JNI
# (jnigen) and ships no keep rules. Without these, R8 renames the plugin's
# methods and the Kotlin types they use, and the app crashes at startup
# (stuck on the splash) with NoSuchMethodError / ClassNotFoundException.
-keep class io.flutter.plugins.sharedpreferences.** { *; }

# Kotlin types looked up by name from Dart: in the plugin's JNI method
# signatures, and by the jni package to drive suspend functions.
-keep class kotlin.coroutines.Continuation { *; }
-keep class kotlin.coroutines.intrinsics.CoroutineSingletons { *; }
-keep class kotlin.coroutines.intrinsics.IntrinsicsKt { *; }
-keep class kotlin.Result { *; }
-keep class kotlin.Result$Failure { *; }
-keep class kotlin.Unit { *; }
-keep class kotlin.jvm.internal.DefaultConstructorMarker { *; }
-keep class kotlin.enums.EnumEntries { *; }
