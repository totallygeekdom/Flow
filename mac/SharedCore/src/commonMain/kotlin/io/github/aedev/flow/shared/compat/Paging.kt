package io.github.aedev.flow.shared.compat

/** As much of androidx.paging as a paging source needs: the Mac asks for each page itself. */
abstract class PagingSource<Key : Any, Value : Any> {
    abstract suspend fun load(params: LoadParams<Key>): LoadResult<Key, Value>

    abstract fun getRefreshKey(state: PagingState<Key, Value>): Key?

    class LoadParams<Key : Any>(val key: Key?)

    sealed class LoadResult<Key : Any, Value : Any> {
        data class Page<Key : Any, Value : Any>(val data: List<Value>, val prevKey: Key?, val nextKey: Key?) :
            LoadResult<Key, Value>()

        data class Error<Key : Any, Value : Any>(val throwable: Throwable) : LoadResult<Key, Value>()
    }
}

class PagingState<Key : Any, Value : Any>

/** A loaded stretch of a feed; only what Android's watched filter does to one. */
class PagingData<T : Any>(val items: List<T>)

fun <T : Any> PagingData<T>.filter(predicate: (T) -> Boolean): PagingData<T> = PagingData(items.filter(predicate))
