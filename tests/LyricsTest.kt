package dev.musicrumble

fun main() {
    check(Lyrics.parse("", "").isEmpty())
    check(Lyrics.parse("\uFEFF[ar: Example]\r\n[ti: Test]\n[offset:-2]").isEmpty())
    check(Lyrics.parse("\uFEFF  One \r\n\r\n Two ", "一\n二\n三") == listOf(
        Line(-1, "One", "一"), Line(-1, "Two", "二"), Line(-1, "", "三")))
    check(Lyrics.parse("", "[00:05]ماء") == listOf(Line(5000, "", "ماء")))
    check(Lyrics.parse("[00:05.1] Sun\n[00:07.12] Tree", "Soleil\nArbre") == listOf(
        Line(5100, "Sun", "Soleil"), Line(7120, "Tree", "Arbre")))
    check(Lyrics.parse("A\nB", "[00:01.012]a\n[00:02.30]b") == listOf(
        Line(1012, "A", "a"), Line(2300, "B", "b")))
    check(Lyrics.parse("[00:04.25][00:01.321]Again\n[00:02:52] <00:02.521>Text\n[offset:-100]") ==
        listOf(Line(1221, "Again", ""), Line(2420, "Text", ""), Line(4150, "Again", "")))
    check(Lyrics.parse("[offset:+25]\n[123:59.003]a").single().ms == 7439028L)
    check(Lyrics.parse("[offset:-900]\n[00:00.20]a").single().ms == 0L)
    val missing = Lyrics.parse("[00:01]a\n[00:01.600]b\n[00:02]c", "[00:01.58]β\n[00:02.05]γ")
    check(missing.map { it.translation } == listOf("", "β", "γ"))
    val extra = Lyrics.parse("[00:01]a\n[00:02]b", "[00:01]α\n[00:01.5]ω\n[00:02]β")
    check(extra == listOf(Line(1000, "a", "α"), Line(1500, "", "ω"), Line(2000, "b", "β")))
    check(Lyrics.parse("[Chorus]\n[00:01]z", "[Part]\n[00:01.50]Z") ==
        listOf(Line(-1, "[Chorus]", "[Part]"), Line(1000, "z", "Z")))
    check(Lyrics.parse("[00:01]x\n[00:03]y", "[00:21]X\n[00:28]Y").last() == Line(3000, "y", "Y"))
    check(runCatching { Lyrics.parse("\u0000binary") }.isFailure)
    check(runCatching { Lyrics.parse("row\n".repeat(5001)) }.isFailure)
    check(runCatching { Lyrics.parse("[00:00]".repeat(1000) + "ab".repeat(500)) }.isFailure)
    println("Lyrics passed for multilingual text, LRC timing, matching, missing lines and input limits.")
}

