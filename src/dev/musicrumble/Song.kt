package dev.musicrumble

/** The URI is private to this installation. Never include it in diagnostics. */
data class Song(val uri:String, val title:String, val artist:String, val album:String,
                val folder:String, val duration:Long, val art:String="")
