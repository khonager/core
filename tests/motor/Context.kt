package android.content
class Context(val motor:android.os.Vibrator?) {
    @Suppress("UNCHECKED_CAST")
    fun <T> getSystemService(type:Class<T>):T? = (
        if (type == android.os.VibratorManager::class.java) android.os.VibratorManager(motor)
        else motor
    ) as T?
}
