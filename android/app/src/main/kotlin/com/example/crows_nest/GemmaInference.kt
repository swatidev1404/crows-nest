package com.example.crows_nest

import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.SamplerConfig

// Each request is independent. Release native memory before returning to Crew Lite.
internal fun generateDraft(path: String, cache: String, prompt: String): String {
    val config = EngineConfig(
        modelPath = path, backend = Backend.CPU(), cacheDir = cache, maxNumTokens = 1024
    )
    val options = ConversationConfig(
        samplerConfig = SamplerConfig(topK = 1, topP = 1.0, temperature = 0.0),
        maxOutputToken = 128
    )
    return Engine(config).use { engine ->
        engine.initialize()
        engine.createConversation(options).use { chat ->
            chat.sendMessage(prompt).toString()
        }
    }
}
