package com.poopalz.core

import kotlinx.serialization.KSerializer
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.Json
import java.time.Instant
import java.time.OffsetDateTime
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit

/** How Poopalz writes JSON: absent rather than null, and unknown fields ignored. */
val PoopalzJson = Json {
    ignoreUnknownKeys = true
    explicitNulls = false
}

/** Dates as the iPhone app writes them: UTC with exactly three decimals. Reads any ISO 8601 date with an offset. */
object InstantSerializer : KSerializer<Instant> {
    private val format = DateTimeFormatter.ofPattern("uuuu-MM-dd'T'HH:mm:ss.SSS'Z'").withZone(ZoneOffset.UTC)
    override val descriptor = PrimitiveSerialDescriptor("Instant", PrimitiveKind.STRING)
    fun text(value: Instant): String = format.format(value)
    override fun serialize(encoder: Encoder, value: Instant) = encoder.encodeString(text(value))
    override fun deserialize(decoder: Decoder): Instant =
        OffsetDateTime.parse(decoder.decodeString()).toInstant().truncatedTo(ChronoUnit.MILLIS)
}
