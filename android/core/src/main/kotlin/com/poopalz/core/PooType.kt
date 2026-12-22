package com.poopalz.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** The 13 kinds of poo on the wheel. Emoji are plain text, drawn by the system font. */
@Serializable
enum class PooType(val emoji: String, val label: String, val hint: GutHint = GutHint()) {
    @SerialName("warning") Warning("🚨", "Warning", GutHint(urgency = true)),
    @SerialName("gassy") Gassy("💨", "Gassy", GutHint(bloating = true)),
    @SerialName("baby") Baby("👶", "Baby", GutHint(bristol = 1..2)),
    @SerialName("perfect") Perfect("👌", "Perfect", GutHint(bristol = 3..4)),
    @SerialName("watery") Watery("💦", "Watery", GutHint(bristol = 6..7)),
    @SerialName("coffee") Coffee("☕️", "Coffee"),
    @SerialName("pizza") Pizza("🍕", "Pizza"),
    @SerialName("beer") Beer("🍺", "Beer"),
    @SerialName("stanky") Stanky("😷", "Stanky"),
    @SerialName("giant") Giant("🐘", "Giant"),
    @SerialName("spicy") Spicy("🔥", "Spicy"),
    @SerialName("explosive") Explosive("💥", "Explosive", GutHint(urgency = true)),
    @SerialName("goodOl") GoodOl("💩", "Good ol'", GutHint(bristol = 3..4));

    /** The name the API and the log use. */
    val id: String get() = name.replaceFirstChar(Char::lowercaseChar)
    val hashtag: String get() = if (this == GoodOl) "#good'ol" else "#$id"

    companion object {
        fun of(id: String?): PooType? = entries.find { it.id == id }
    }
}

/** What a kind quietly suggests about the gut (health-research.md §1). The person's own Bristol pick always wins. */
data class GutHint(val bristol: IntRange? = null, val urgency: Boolean = false, val bloating: Boolean = false) {
    val form: StoolForm?
        get() = bristol?.let { range -> StoolForm.of(range.first).takeIf { it == StoolForm.of(range.last) } }
}

/** The Bristol Stool Form Scale, 1 (hard lumps) to 7 (watery), in our own plain words. */
enum class BristolType(val summary: String) {
    One("Separate hard lumps"),
    Two("Lumpy and sausage-shaped"),
    Three("Sausage with cracks"),
    Four("Smooth and soft, like a snake"),
    Five("Soft blobs with clear edges"),
    Six("Mushy, fluffy pieces"),
    Seven("Watery, no solid pieces");

    val number: Int get() = ordinal + 1
    val form: StoolForm get() = StoolForm.of(number)
}

/** A coarse band of form, as Rome IV groups Bristol types. */
enum class StoolForm(val words: String) {
    Hard("on the hard side"),
    Middle("in the comfy middle"),
    Loose("on the loose side");

    companion object {
        fun of(bristol: Int): StoolForm = if (bristol <= 2) Hard else if (bristol >= 6) Loose else Middle
    }
}

/** Things worth noticing. Private: never shared with pals, and only ever leaves the phone encrypted. */
@Serializable
enum class GutNotice(val label: String) {
    @SerialName("blood") Blood("Blood"),
    @SerialName("black") Black("Black stool"),
    @SerialName("pale") Pale("Pale stool"),
    @SerialName("pain") Pain("Pain"),
    @SerialName("constipation") Constipation("Constipated"),
    @SerialName("diarrhea") Diarrhea("The runs"),
    @SerialName("bloating") Bloating("Bloated"),
    @SerialName("cramps") Cramps("Cramps");

    /** Blood, black (tarry) and pale (chalky) stool are worth getting checked even once. */
    val isRedFlag: Boolean get() = this == Blood || this == Black || this == Pale
}
