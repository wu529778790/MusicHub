package com.example.musichub

import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.android.FlutterActivity

// 后台播放保活：继承 AudioServiceActivity 让 audio_service 管理媒体会话。
class MainActivity : AudioServiceActivity()
