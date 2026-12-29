package app.bpmine.android

import android.content.Context
import android.provider.MediaStore

data class LocalAudioTrack(
    val id: String,
    val title: String,
    val artist: String,
    val durationMs: Long,
    val uri: String,
)

object MediaStoreScanner {
    fun scan(context: Context): List<LocalAudioTrack> {
        val result = mutableListOf<LocalAudioTrack>()
        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.DATA,
        )
        val selection = "${MediaStore.Audio.Media.IS_MUSIC} != 0"
        context.contentResolver.query(
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
            projection,
            selection,
            null,
            "${MediaStore.Audio.Media.TITLE} ASC",
        )?.use { cursor ->
            val idIdx = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
            val titleIdx = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
            val artistIdx = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
            val durIdx = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
            val dataIdx = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATA)
            while (cursor.moveToNext()) {
                val id = cursor.getLong(idIdx)
                result.add(
                    LocalAudioTrack(
                        id = "local:$id",
                        title = cursor.getString(titleIdx) ?: "",
                        artist = cursor.getString(artistIdx) ?: "",
                        durationMs = cursor.getLong(durIdx),
                        uri = cursor.getString(dataIdx) ?: "",
                    )
                )
            }
        }
        return result
    }
}
