Twins for Android's Home loader. Android's own loader classes are compiled as they are
(see `sharedFiles` in build.gradle.kts); these stand in for the Room, DataStore and
Hilt classes they depend on, reading from what the Swift app passes in (`MacHomeData`).
When upstream changes one of the originals, mirror it here.
