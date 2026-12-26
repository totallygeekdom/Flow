// Stand-ins for androidx.lifecycle, so Android's ViewModels run as they are.
package io.github.aedev.flow.shared.compat

import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO
import kotlinx.coroutines.SupervisorJob

/**
 * Where a ViewModel's own state is read and changed: one coroutine at a time, like Android's
 * main thread, but off the Mac's, so parsing never stalls the window.
 */
val ViewModelDispatcher: CoroutineDispatcher = Dispatchers.IO.limitedParallelism(1)

/** An uncaught failure would close the whole Mac app, so it is logged instead. */
private val logFailures = CoroutineExceptionHandler { _, error -> Log.e("ViewModel", "A background task failed", error) }

abstract class ViewModel {
    internal val scope = CoroutineScope(SupervisorJob() + ViewModelDispatcher + logFailures)
}

val ViewModel.viewModelScope: CoroutineScope get() = scope

/** Hilt: the Mac builds its objects by hand. */
@Target(AnnotationTarget.CLASS)
annotation class HiltViewModel
