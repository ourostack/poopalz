package com.poopalz.core

import kotlinx.serialization.Serializable
import java.time.Duration
import java.time.Instant

/** A drop waiting to be sent: the kind, who to tell and when. Never any health details. */
@Serializable
data class OutboxDrop(
    val type: PooType,
    /** Pal ids, or null for every pal. */
    val to: List<String>?,
    @Serializable(InstantSerializer::class) val at: Instant,
    /** The private log entry it came from. */
    val logEntry: String? = null,
    /** Sent as `clientId`, so a retry never makes a second drop. */
    val id: String = newId(),
    val attempts: Int = 0,
    @Serializable(InstantSerializer::class) val nextAttempt: Instant = at,
)

/** Drops that couldn't be sent yet, oldest first. */
@Serializable
data class Outbox(val items: List<OutboxDrop> = emptyList()) {
    fun add(drop: OutboxDrop) = if (items.any { it.id == drop.id }) this else Outbox(items + drop)
    fun remove(id: String) = Outbox(items.filter { it.id != id })

    /** Without the drops too old for the API to take. */
    fun fresh(now: Instant) = Outbox(items.filter { Duration.between(it.at, now) <= MAX_AGE })

    fun failed(id: String, now: Instant) = Outbox(items.map {
        if (it.id == id) it.copy(attempts = it.attempts + 1, nextAttempt = now + backoff(it.attempts + 1)) else it
    })

    val nextAttempt: Instant? get() = items.minOfOrNull { it.nextAttempt }

    companion object {
        /** The API refuses drops more than a day old. */
        val MAX_AGE: Duration = Duration.ofSeconds(86_400 - 300)

        /** 5 s, 10 s, 20 s and so on, up to 15 minutes. */
        fun backoff(attempts: Int): Duration = Duration.ofSeconds(minOf(5L shl (attempts - 1).coerceIn(0, 20), 15 * 60L))

        /** False when the API will never take it: too old, not a pal any more, or invalid. */
        fun shouldRetry(error: PoopalzError): Boolean = error.status.let { it == 0 || it == 401 || it == 408 || it == 429 || it >= 500 }
    }
}
