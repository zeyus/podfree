package com.zeyus.podfree

import com.ryanheise.audioservice.AudioServiceActivity

// AudioServiceActivity keeps one Flutter engine shared with the background
// playback service, so the player keeps running when the UI is closed.
class MainActivity : AudioServiceActivity()
