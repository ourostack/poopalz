package com.poopalz.core

import kotlinx.serialization.Serializable
import java.time.Instant

/** You, as the API knows you. */
@Serializable
data class Account(val id: String, val name: String, val handle: String, val inviteCode: String, val signIns: List<String> = emptyList(), val token: String? = null)

@Serializable
data class Pal(val id: String, val name: String, val handle: String? = null, @Serializable(InstantSerializer::class) val since: Instant? = null)

/** Who an invite is from. */
@Serializable
data class Inviter(val name: String, val handle: String)

@Serializable
data class Person(val id: String, val name: String, val handle: String? = null)

@Serializable
data class Reaction(val from: Person, val emoji: String, @Serializable(InstantSerializer::class) val at: Instant)

/** The reaction wheel, in its order. */
enum class ReactionEmoji(val emoji: String, val label: String) {
    RaisedHands("🙌", "Raised hands"),
    Clap("👏", "Clap"),
    Joy("😂", "Tears of joy"),
    Nauseated("🤢", "Gross"),
    Salute("🫡", "Salute"),
    Fire("🔥", "Fire"),
    Muscle("💪", "Strong"),
    Roll("🧻", "Toilet roll"),
}

data class Tally(val emoji: String, val count: Int, val mine: Boolean)

/** One drop in the feed, yours or a pal's. */
@Serializable
data class FeedItem(
    val id: String,
    val from: Person,
    val type: PooType,
    @Serializable(InstantSerializer::class) val at: Instant,
    val mine: Boolean,
    val reactions: List<Reaction> = emptyList(),
) {
    /** Each emoji with its count and whether you sent one, in reaction-wheel order. */
    fun tally(me: String?): List<Tally> =
        (ReactionEmoji.entries.map { it.emoji } + reactions.map { it.emoji }).distinct().mapNotNull { emoji ->
            val matching = reactions.filter { it.emoji == emoji }
            if (matching.isEmpty()) null else Tally(emoji, matching.size, matching.any { it.from.id == me })
        }
}

/** `nextBefore` goes back as `before` for the next page. Null at the end. */
@Serializable
data class FeedPage(val items: List<FeedItem>, val nextBefore: String? = null)

@Serializable
data class Drop(val id: String, val type: PooType, @Serializable(InstantSerializer::class) val at: Instant, val recipientCount: Int? = null)

/** The API's answer about a handle. `suggestion` is a free one near a taken one. */
@Serializable
data class HandleCheck(val available: Boolean, val reason: String? = null, val suggestion: String? = null)

/** The backed-up log, still sealed. */
@Serializable
data class SealedLog(val version: Long, val keyId: String, val blob: String)

/** What a push is about. `dropId` is null for a new pal. */
data class PushRoute(val kind: Kind, val dropId: String?) {
    enum class Kind { Drop, Reaction, Pal }

    companion object {
        fun of(kind: String?, dropId: String?): PushRoute? {
            val found = Kind.entries.find { it.name.lowercase() == kind } ?: return null
            val drop = dropId?.ifEmpty { null }
            return if (found == Kind.Pal || drop != null) PushRoute(found, drop) else null
        }
    }
}

sealed interface SignIn {
    data class Google(val idToken: String, val nonce: String) : SignIn

    /** `verifier` is the secret made when the link was asked for, so a link works only on the phone that asked. */
    data class Link(val link: String, val verifier: String) : SignIn
}

sealed interface SignInResult {
    data class SignedIn(val account: Account) : SignInResult

    /** Someone new: make their account with this proof, within the hour. */
    data class New(val proof: String) : SignInResult
}

/** Everything Poopalz counts. The server adds one to today's total, so it never learns who did it. */
enum class ProductEvent(val id: String) {
    SignupDone("signup_done"),
    InviteSent("invite_sent"),
    InviteAccepted("invite_accepted"),
    DropLogged("drop_logged"),
}

/** Why a call failed, in words for a person. `status` is 0 when no usable answer came back. */
class PoopalzError(val status: Int, val code: String, message: String) : Exception(message) {
    val isUnauthorized: Boolean get() = status == 401 && code == "unauthorized"
    val isLogConflict: Boolean get() = code == "log_conflict"
    val isProofExpired: Boolean get() = code == "proof_expired"
    val isAboutHandle: Boolean get() = code == "handle_taken" || code == "invalid_handle"

    companion object {
        const val UNREACHABLE = "unreachable"
        fun unreachable() = PoopalzError(0, UNREACHABLE, "Can't reach Poopalz right now. Your log is safe on this phone.")
        fun signedOut() = PoopalzError(0, "signed_out", "You're not signed in yet.")
        fun badResponse() = PoopalzError(0, "bad_response", "Poopalz sent something odd back. Try again in a moment.")
    }
}
