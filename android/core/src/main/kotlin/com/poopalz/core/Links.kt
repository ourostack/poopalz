package com.poopalz.core

import java.net.URI

/** The links that open the app: a pal's invite, and an emailed sign-in. */
object Links {
    const val HOST = "poopalz.com"
    private val CODE = Regex("[a-z0-9_-]{3,64}")
    private val TOKEN = Regex("[A-Za-z0-9_-]{40,64}")

    fun invite(code: String) = "https://$HOST/p/$code"

    /** The code in https://poopalz.com/p/CODE, www., or poopalz://p/CODE. */
    fun inviteCode(link: String): String? {
        val uri = parse(link) ?: return null
        val path = uri.path.orEmpty().split("/").filter { it.isNotEmpty() }
        val parts = if (uri.scheme.equals("poopalz", true)) listOfNotNull(uri.host) + path else if (isOurs(uri)) path else return null
        return if (parts.size >= 2 && parts[0] == "p") clean(parts[1]) else null
    }

    /** A code someone typed or pasted: the code alone, or a whole link. */
    fun codeFromInput(input: String): String? {
        val text = input.trim()
        return if ("/" !in text) clean(text) else inviteCode(if ("://" in text) text else "https://$text")
    }

    /** The invite in what Google Play says brought this install: `invite=CODE`. */
    fun codeFromReferrer(referrer: String): String? =
        referrer.split("&").firstOrNull { it.startsWith("invite=") }?.let { clean(it.removePrefix("invite=")) }

    /** The secret in https://poopalz.com/signin#SECRET. */
    fun signInToken(link: String): String? =
        parse(link)?.takeIf { isOurs(it) && it.path?.trimEnd('/') == "/signin" }?.fragment?.takeIf(TOKEN::matches)

    private fun parse(link: String): URI? = runCatching { URI(link.trim()) }.getOrNull()
    private fun isOurs(uri: URI) =
        (uri.scheme.equals("https", true) || uri.scheme.equals("http", true)) && uri.host?.lowercase()?.removePrefix("www.") == HOST

    private fun clean(code: String): String? = code.trim().lowercase().takeIf(CODE::matches)
}
