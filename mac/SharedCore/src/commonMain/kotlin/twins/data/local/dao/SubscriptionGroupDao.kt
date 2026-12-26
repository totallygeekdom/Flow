// Twin of app/src/main/java/io/github/aedev/flow/data/local/dao/SubscriptionGroupDao.kt, kept in a JSON file.
package io.github.aedev.flow.data.local.dao

import io.github.aedev.flow.data.local.JsonFile
import io.github.aedev.flow.data.local.entity.SubscriptionGroupEntity
import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.shared.compat.synchronized
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.serialization.builtins.ListSerializer

class SubscriptionGroupDao(file: File) {
    private val store = JsonFile(file, ListSerializer(SubscriptionGroupEntity.serializer()))
    private val groups = MutableStateFlow(store.read().orEmpty().sortedBy { it.sortOrder })

    private fun edit(change: (List<SubscriptionGroupEntity>) -> List<SubscriptionGroupEntity>) {
        synchronized(this) {
            val changed = change(groups.value).sortedBy(SubscriptionGroupEntity::sortOrder)
            // Saved before anyone sees it, so what has been on screen survives a quit.
            store.write(changed)
            groups.value = changed
        }
    }

    fun getAllGroups(): Flow<List<SubscriptionGroupEntity>> = groups

    suspend fun getAllGroupsOnce(): List<SubscriptionGroupEntity> = groups.value

    suspend fun insertGroup(group: SubscriptionGroupEntity) = edit { all -> all.filterNot { it.name == group.name } + group }

    suspend fun insertAll(groups: List<SubscriptionGroupEntity>) {
        groups.forEach { insertGroup(it) }
    }

    suspend fun updateGroup(group: SubscriptionGroupEntity) = edit { all -> all.map { if (it.name == group.name) group else it } }

    suspend fun updateSortOrder(name: String, sortOrder: Int) =
        edit { all -> all.map { if (it.name == name) it.copy(sortOrder = sortOrder) else it } }

    suspend fun setOrder(names: List<String>) {
        names.forEachIndexed { index, name -> updateSortOrder(name, index) }
    }

    suspend fun deleteGroup(name: String) = edit { all -> all.filterNot { it.name == name } }

    suspend fun exists(name: String): Boolean = groups.value.any { it.name == name }
}
