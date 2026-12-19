package com.zeyus.podfree

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Bundle
import android.os.IBinder
import com.ryanheise.audioservice.AudioService
import com.ryanheise.audioservice.AudioServiceActivity

// AudioServiceActivity keeps one Flutter engine shared with the background
// playback service, so the player keeps running when the UI is closed.
class MainActivity : AudioServiceActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        keepPlaybackService(applicationContext)
        super.onCreate(savedInstanceState)
    }

    private companion object {
        var kept = false

        /**
         * Keeps the playback service for as long as the process lives.
         *
         * Android stops it a minute after a pause, and then it's only held by
         * audio_service's own connection, which is renewed with each new activity.
         * So reopening the app could replace the service under a running Flutter
         * engine, which audio_service (0.18.19) doesn't recover from: the new one
         * has no episode, and its buttons aren't connected to anything.
         */
        fun keepPlaybackService(app: Context) {
            if (kept) return
            kept = app.bindService(
                Intent(app, AudioService::class.java),
                object : ServiceConnection {
                    override fun onServiceConnected(name: ComponentName, service: IBinder) {}
                    override fun onServiceDisconnected(name: ComponentName) {}
                },
                Context.BIND_AUTO_CREATE,
            )
        }
    }
}
