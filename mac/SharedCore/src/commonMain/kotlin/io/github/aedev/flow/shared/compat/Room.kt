// Stand-ins for the Room annotations on the shared records. The Mac keeps them in JSON files
// (see the DAO twins), so these only document.
package io.github.aedev.flow.shared.compat

@Target(AnnotationTarget.CLASS)
annotation class Entity(val tableName: String = "")

@Target(AnnotationTarget.VALUE_PARAMETER, AnnotationTarget.FIELD, AnnotationTarget.PROPERTY)
annotation class PrimaryKey(val autoGenerate: Boolean = false)

@Target(AnnotationTarget.VALUE_PARAMETER, AnnotationTarget.FIELD, AnnotationTarget.PROPERTY)
annotation class ColumnInfo(val name: String = "", val defaultValue: String = "")
