# flutter_local_notifications serialises scheduled notifications with Gson.
# Without these rules R8 strips generic signatures in release builds and
# zonedSchedule() fails ("Missing type parameter"), so alarms never fire.
-keep class com.dexterous.** { *; }

# Gson (https://github.com/google/gson/blob/main/examples/android-proguard-example/proguard.cfg)
-keepattributes Signature
-keepattributes *Annotation*
-keepattributes EnclosingMethod
-keepattributes InnerClasses
-dontwarn sun.misc.**
-keep class com.google.gson.** { *; }
-keep class * extends com.google.gson.TypeAdapter
-keep class * implements com.google.gson.TypeAdapterFactory
-keep class * implements com.google.gson.JsonSerializer
-keep class * implements com.google.gson.JsonDeserializer
-keepclassmembers,allowobfuscation class * {
  @com.google.gson.annotations.SerializedName <fields>;
}
-keep,allowobfuscation,allowshrinking class com.google.gson.reflect.TypeToken
-keep,allowobfuscation,allowshrinking class * extends com.google.gson.reflect.TypeToken
