package io.nekohasekai.sagernet.ui

import android.content.Intent
import android.os.Build
import android.os.Bundle
import io.nekohasekai.sagernet.R
import io.nekohasekai.sagernet.database.ProxyEntity
import top.nkbe.mikubox.ui.component.setMikuContent
import top.nkbe.mikubox.ui.page.profiles.ProfileSelectorScreen

class ProfileSelectActivity : ThemedActivity(),
    ConfigurationFragment.SelectCallback {

    companion object {
        const val EXTRA_SELECTED = "selected"
        const val EXTRA_PROFILE_ID = "id"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val selected: ProxyEntity? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(EXTRA_SELECTED, ProxyEntity::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(EXTRA_SELECTED) as? ProxyEntity
        }
        val selectedId = selected?.id ?: intent.getLongExtra(EXTRA_PROFILE_ID, 0L)

        setMikuContent {
            ProfileSelectorScreen(
                titleRes = R.string.select_profile,
                initialSelectedProfileId = selectedId,
                onSelectProfile = ::returnProfile,
                onClose = ::finish,
            )
        }
    }

    override fun returnProfile(profileId: Long) {
        setResult(RESULT_OK, Intent().apply {
            putExtra(EXTRA_PROFILE_ID, profileId)
        })
        finish()
    }
}
