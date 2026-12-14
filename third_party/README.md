# Dependencias con parche local

## just_audio 0.10.5

Copia de `just_audio` 0.10.5 (licencia MIT, ver `just_audio/LICENSE`) con un
único cambio en `android/src/main/java/com/ryanheise/just_audio/AudioPlayer.java`:

- Media3 asigna la sesión de audio de forma diferida. Sin sesión, el plugin no
  crea el ecualizador ni el normalizador y, al activar el reproductor, la
  lectura de parámetros del ecualizador falla y la reproducción no arranca.
- El parche genera una sesión con `AudioManager.generateAudioSessionId()` al
  crear el reproductor y la asigna a Media3, de modo que los efectos existen
  desde el primer momento. Las notificaciones de sesión sin asignar se ignoran.

Se retirará cuando una versión publicada del plugin incluya un arreglo equivalente.
