package com.example.epub_listener

import com.ryanheise.audioservice.AudioServiceActivity

/** 继承 AudioServiceActivity 以共享 FlutterEngine，保证后台音频服务可用。 */
class MainActivity : AudioServiceActivity()
