package com.poopalz.core

/** How the encrypted backup of the log is doing. */
enum class Backup {
    Off,
    On,
    /** There's a backup, and this phone doesn't have its key. */
    NeedsKey,
    /** A newer Poopalz wrote the backup. */
    NeedsUpdate,
    /** Another phone deleted the backup, so this one stopped. */
    Deleted,
}

/** Saves the log to the API, encrypted on the phone, and brings back what other phones logged (`api/LOG-FORMAT.md`). */
class LogBackup(private val api: PoopalzService, private val keys: KeyVault) {
    /** What a round did: `log` is what's now saved, to merge into the log as it is by then. */
    class Round(val state: Backup, val log: GutLog? = null)

    /** Reads, merges and saves. `savedBefore` tells a deleted backup from one that was never made. */
    suspend fun sync(accountId: String, log: GutLog, savedBefore: Boolean): Round {
        repeat(TRIES) {
            val server = api.log()
            val held = keys.keys(accountId)
            val key: LogKey
            var merged = log
            if (server == null) {
                if (savedBefore) return Round(Backup.Deleted)
                key = held.firstOrNull() ?: LogKey.random().also { keys.save(accountId, it) }
            } else {
                key = held.find { it.id == server.keyId } ?: return Round(Backup.NeedsKey)
                val theirs = key.open(server.blob, accountId) ?: return Round(Backup.NeedsUpdate)
                merged = log.merge(theirs)
                if (merged == theirs) return Round(Backup.On, merged)
            }
            try {
                api.saveLog(server?.version ?: 0, key.id, key.seal(merged, accountId))
                return Round(Backup.On, merged)
            } catch (error: PoopalzError) {
                if (!error.isLogConflict) throw error
            }
        }
        throw PoopalzError.unreachable()
    }

    /** Deletes the backup, whichever phone saved it last. */
    suspend fun delete() {
        repeat(TRIES) {
            val server = api.log() ?: return
            try {
                return api.deleteLog(server.version)
            } catch (error: PoopalzError) {
                if (!error.isLogConflict) throw error
            }
        }
        throw PoopalzError.unreachable()
    }

    /** Takes a key copied from another phone. */
    suspend fun paste(accountId: String, text: String) {
        val key = LogKey.of(text) ?: throw PoopalzError(400, "bad_key", "That doesn't look like a Poopalz key.")
        val server = api.log()
        if (server != null && server.keyId != key.id) throw PoopalzError(400, "wrong_key", "That key is for a different backup.")
        if (keys.keys(accountId).none { it.id == key.id }) keys.save(accountId, key)
    }

    private companion object { const val TRIES = 4 }
}
