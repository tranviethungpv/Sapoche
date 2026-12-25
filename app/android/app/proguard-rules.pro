# R8 shrinks the libraries (Guava, protobuf, Media3, coroutines...) and leaves what is reached by name alone.

# Of NewPipeExtractor only the protobuf messages are reached by name, and made by it: without this a song with several audio
# tracks (dubbed) could not be read. The other names stay too, so that a failure in the log can be read
-keep class org.schabi.newpipe.extractor.services.youtube.protos.** { *; }
-keepnames class org.schabi.newpipe.** { *; }
# Rhino, which it runs the player's scripts with, reaches parts of itself by name
-keep class org.mozilla.javascript.** { *; }

# Our own code: the Flutter bridge, the services the manifest names, the workers WorkManager makes by name and the
# classes kotlinx.serialization and org.json read by name. It is small next to the libraries.
-keep class app.sapoche.** { *; }

# Rhino also has parts for a desktop JVM that need classes Android does not have; they are never reached here
-dontwarn java.beans.**
-dontwarn javax.script.**
-dontwarn jdk.dynalink.**

# WorkManager keeps its jobs in a Room database that Room makes by name, and makes the workers by name too (it is what
# stopped the app at the very start when these were not kept)
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class * extends androidx.work.ListenableWorker { <init>(...); }
