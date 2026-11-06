package com.jm.notes

import java.io.File

/** Only abandoned private capture roots; never follows a path outside cache. */
internal object GlassesCaptureStorage {
    private val name = Regex("jm_glasses_session_[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")
    private val temporary = Regex("(?:jm_glasses_capture_|jm-ocr-)[A-Za-z0-9]+")

    fun prune(cache: File, candidates: List<File>) {
        val base = cache.canonicalFile
        candidates.forEach { file ->
            runCatching {
                if ((name.matches(file.name) || temporary.matches(file.name)) && file.isDirectory &&
                    file.canonicalFile == file.absoluteFile && file.canonicalFile.parentFile == base) {
                    file.deleteRecursively()
                }
            }
        }
    }
}
