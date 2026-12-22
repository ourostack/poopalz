package com.poopalz.core

import java.text.Normalizer

/** The handle rule the API enforces, so most mistakes are caught as you type. The API has the last word. */
object Handle {
    const val MAX = 20
    private val letters = ('a'..'z') + ('0'..'9')

    /** What you typed, as it will be stored. */
    fun clean(input: String): String = input.trim().lowercase().removePrefix("@")

    /** What's wrong with a cleaned handle, or null when its shape is fine. */
    fun problem(handle: String): String? = when {
        handle.any { it !in letters && it != '-' && it != '_' } -> "Letters, numbers, - and _ only."
        handle.length < 3 -> "At least 3 characters."
        handle.length > MAX -> "$MAX characters at most."
        handle.first() !in letters || handle.last() !in letters -> "Start and end with a letter or number."
        else -> null
    }

    /** A first guess from a name, or empty when the name has nothing to use. */
    fun suggestion(name: String): String =
        Normalizer.normalize(name, Normalizer.Form.NFKD).lowercase().filter { it in letters }.take(MAX).takeIf { problem(it) == null }.orEmpty()
}
