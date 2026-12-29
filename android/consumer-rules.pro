# From Android Gradle plugin 9, R8 removes constructors that the native SDK's WorkManager
# 2.9.1 calls by name. Without these rules a release build closes on start.
# The Push SDK doesn't carry them itself.
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class * extends androidx.work.InputMerger { <init>(); }

# From Android Gradle plugin 9, "-keep class X" no longer keeps X's constructor. The Push
# SDK's versions of Firebase and Glide create these classes by name and still rely on it.
-keepclassmembers class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }
-keepclassmembers class * implements com.bumptech.glide.module.GlideModule { <init>(); }
