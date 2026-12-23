package io.github.aedev.flow.sync2

import io.github.aedev.flow.sync.crypto.SyncBytes
import io.github.aedev.flow.sync.crypto.SyncCrypto
import io.github.aedev.flow.sync2.crypto.MemberSecrets
import io.github.aedev.flow.sync2.roster.Draft
import io.github.aedev.flow.sync2.roster.Op

// The two helpers the shared tests need from Android's LinkedGroup.kt. The rest of that file needs Room.
fun newMember() = MemberSecrets(SyncCrypto.randomBytes(32), SyncCrypto.randomBytes(32))

fun draft(
    op: Op,
    signer: MemberSecrets,
) = Draft(op, SyncBytes.toHex(signer.did))
