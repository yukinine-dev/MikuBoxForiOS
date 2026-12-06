package top.nkbe.mikubox.ui.page.profiles

import androidx.annotation.StringRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import io.nekohasekai.sagernet.GroupOrder
import io.nekohasekai.sagernet.GroupType
import io.nekohasekai.sagernet.R
import io.nekohasekai.sagernet.database.DataStore
import io.nekohasekai.sagernet.database.ProxyEntity
import io.nekohasekai.sagernet.database.SagerDatabase
import io.nekohasekai.sagernet.ktx.Logs
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import top.nkbe.mikubox.ui.component.MikuSoftCard
import top.nkbe.mikubox.ui.theme.MikuTheme
import top.nkbe.mikubox.ui.theme.mikuContrastColor
import top.nkbe.mikubox.ui.viewmodel.ProfileGroupChip

@Composable
fun ProfileSelectorScreen(
    @StringRes titleRes: Int,
    initialSelectedProfileId: Long,
    initialGroupId: Long = DataStore.selectedGroup,
    onSelectProfile: (Long) -> Unit,
    onClose: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    val ext = MikuTheme.extendedColors
    val onPrimaryContrast = remember(colors.primary) { mikuContrastColor(colors.primary) }

    var groups by remember { mutableStateOf<List<ProfileGroupChip>>(emptyList()) }
    var selectedGroupId by rememberSaveable { mutableLongStateOf(initialGroupId) }
    var profilesInGroup by remember { mutableStateOf<List<ProxyEntity>>(emptyList()) }
    var searchQuery by rememberSaveable { mutableStateOf("") }
    var isLoading by remember { mutableStateOf(true) }

    LaunchedEffect(Unit) {
        val loadedGroups = withContext(Dispatchers.IO) {
            val allGroups = SagerDatabase.groupDao.allGroups()
            val visible = allGroups.filter { grp ->
                !grp.ungrouped || SagerDatabase.proxyDao.countByGroup(grp.id) > 0L || allGroups.size == 1
            }
            val selectedProfileGroup = if (initialSelectedProfileId > 0L) {
                SagerDatabase.proxyDao.getById(initialSelectedProfileId)?.groupId
            } else {
                null
            }
            val chips = visible.map { grp ->
                ProfileGroupChip(
                    id = grp.id,
                    name = grp.displayName(),
                    count = SagerDatabase.proxyDao.countByGroup(grp.id).toInt(),
                    order = grp.order,
                    isSubscription = grp.type == GroupType.SUBSCRIPTION,
                )
            }
            val resolvedGroupId = when {
                selectedProfileGroup != null && chips.any { it.id == selectedProfileGroup } -> selectedProfileGroup
                chips.any { it.id == selectedGroupId } -> selectedGroupId
                else -> chips.firstOrNull()?.id ?: 0L
            }
            chips to resolvedGroupId
        }
        groups = loadedGroups.first
        selectedGroupId = loadedGroups.second
    }

    LaunchedEffect(selectedGroupId, groups) {
        if (selectedGroupId == 0L) {
            profilesInGroup = emptyList()
            isLoading = false
            return@LaunchedEffect
        }
        isLoading = true
        val order = groups.firstOrNull { it.id == selectedGroupId }?.order ?: GroupOrder.ORIGIN
        val loaded = withContext(Dispatchers.IO) {
            SagerDatabase.proxyDao.getByGroup(selectedGroupId)
                .filter {
                    try {
                        it.requireBean()
                        true
                    } catch (e: Throwable) {
                        Logs.w("Skipping corrupted profile ${it.id}: ${e.message}")
                        false
                    }
                }
                .let { list ->
                    when (order) {
                        GroupOrder.BY_NAME -> list.sortedBy { it.displayName().lowercase() }
                        GroupOrder.BY_DELAY -> list.sortedWith(
                            compareBy<ProxyEntity> {
                                if (it.status == 1 && it.ping > 0) 0 else 1
                            }.thenBy {
                                if (it.status == 1 && it.ping > 0) it.ping else Int.MAX_VALUE
                            }
                        )
                        else -> list.sortedBy { it.userOrder }
                    }
                }
        }
        profilesInGroup = loaded
        isLoading = false
    }

    val filteredProfiles = remember(profilesInGroup, searchQuery) {
        val q = searchQuery.trim().lowercase()
        if (q.isEmpty()) {
            profilesInGroup
        } else {
            profilesInGroup.filter { entity ->
                entity.displayName().lowercase().contains(q) ||
                    entity.displayType().lowercase().contains(q) ||
                    entity.displayAddress().lowercase().contains(q)
            }
        }
    }

    Surface(
        modifier = Modifier.fillMaxSize(),
        color = colors.surface,
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .statusBarsPadding(),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 8.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                IconButton(onClick = onClose) {
                    Icon(
                        painter = painterResource(id = R.drawable.ic_navigation_close),
                        contentDescription = stringResource(android.R.string.cancel),
                        tint = colors.onSurface,
                    )
                }
                Text(
                    text = stringResource(titleRes),
                    style = MaterialTheme.typography.titleLarge,
                    fontWeight = FontWeight.ExtraBold,
                    color = colors.onSurface,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
            }

            OutlinedTextField(
                value = searchQuery,
                onValueChange = { searchQuery = it },
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp),
                placeholder = {
                    Text(
                        text = stringResource(R.string.search_apps),
                        style = MaterialTheme.typography.bodyMedium,
                    )
                },
                singleLine = true,
                shape = CircleShape,
                colors = OutlinedTextFieldDefaults.colors(
                    focusedContainerColor = colors.surfaceContainerLow,
                    unfocusedContainerColor = colors.surfaceContainerLow,
                    focusedBorderColor = colors.primary,
                    unfocusedBorderColor = colors.outlineVariant.copy(alpha = 0.5f),
                ),
            )

            if (groups.size > 1) {
                LazyRow(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(vertical = 10.dp),
                    contentPadding = PaddingValues(horizontal = 16.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    items(items = groups, key = { it.id }) { chip ->
                        val selected = chip.id == selectedGroupId
                        Surface(
                            shape = CircleShape,
                            color = if (selected) colors.primary else colors.surfaceContainerHigh,
                            contentColor = if (selected) onPrimaryContrast else colors.onSurfaceVariant,
                            modifier = Modifier
                                .clip(CircleShape)
                                .clickable { selectedGroupId = chip.id },
                        ) {
                            Text(
                                text = "${chip.name} (${chip.count})",
                                style = MaterialTheme.typography.labelLarge,
                                fontWeight = FontWeight.Bold,
                                modifier = Modifier.padding(horizontal = 14.dp, vertical = 7.dp),
                            )
                        }
                    }
                }
            } else {
                Spacer(Modifier.height(10.dp))
            }

            if (isLoading) {
                Box(
                    modifier = Modifier.fillMaxSize(),
                    contentAlignment = Alignment.Center,
                ) {
                    CircularProgressIndicator()
                }
            } else if (filteredProfiles.isEmpty()) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(24.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = stringResource(R.string.profile_empty),
                        style = MaterialTheme.typography.bodyMedium,
                        color = colors.onSurfaceVariant,
                    )
                }
            } else {
                LazyColumn(
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(horizontal = 16.dp, vertical = 4.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    items(items = filteredProfiles, key = { it.id }) { entity ->
                        val isSelected = entity.id == initialSelectedProfileId
                        MikuSoftCard(
                            modifier = Modifier.fillMaxWidth(),
                            containerColor = if (isSelected) {
                                colors.primaryContainer.copy(alpha = 0.42f)
                            } else {
                                colors.surfaceContainerLow
                            },
                            borderColor = if (isSelected) {
                                colors.primary
                            } else {
                                colors.outlineVariant.copy(alpha = 0.4f)
                            },
                            cornerRadius = 18.dp,
                            onClick = { onSelectProfile(entity.id) },
                        ) {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 14.dp, vertical = 11.dp),
                            ) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .size(if (isSelected) 10.dp else 8.dp)
                                            .clip(CircleShape)
                                            .background(
                                                if (isSelected) colors.primary
                                                else colors.onSurfaceVariant.copy(alpha = 0.28f)
                                            ),
                                    )
                                    Spacer(Modifier.width(10.dp))
                                    Text(
                                        text = entity.displayName(),
                                        style = MaterialTheme.typography.titleSmall,
                                        fontWeight = if (isSelected) FontWeight.ExtraBold else FontWeight.Bold,
                                        color = colors.onSurface,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                        modifier = Modifier.weight(1f),
                                    )
                                    if (entity.status == 1 && entity.ping > 0) {
                                        Spacer(Modifier.width(8.dp))
                                        Text(
                                            text = stringResource(R.string.available, entity.ping),
                                            style = MaterialTheme.typography.labelSmall,
                                            fontWeight = FontWeight.Bold,
                                            color = if (entity.ping <= 180) ext.success else ext.warning,
                                        )
                                    }
                                }
                                Spacer(Modifier.height(4.dp))
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                ) {
                                    Surface(
                                        shape = CircleShape,
                                        color = colors.primary.copy(alpha = 0.12f),
                                        contentColor = colors.primary,
                                    ) {
                                        Text(
                                            text = entity.displayType(),
                                            style = MaterialTheme.typography.labelSmall,
                                            fontWeight = FontWeight.Bold,
                                            modifier = Modifier.padding(horizontal = 8.dp, vertical = 2.dp),
                                        )
                                    }
                                    val addr = entity.displayAddress()
                                    if (addr.isNotBlank()) {
                                        Text(
                                            text = addr,
                                            style = MaterialTheme.typography.bodySmall,
                                            color = colors.onSurfaceVariant,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                    }
                                }
                            }
                        }
                    }
                    item(key = "selector_bottom_spacer") {
                        Spacer(Modifier.height(12.dp).navigationBarsPadding())
                    }
                }
            }
        }
    }
}
