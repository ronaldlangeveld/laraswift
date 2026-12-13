import LaraswiftDatabase
import LaraswiftHttp
import LaraswiftQuery
import LaraswiftValidation

extension Rule {

    /// The value must not exist in table.column.
    public static func unique(_ table: String, _ column: String) -> Rule {
        fatalError("NOT_IMPLEMENTED: database-validation.unique")
    }

    /// unique, but ignores the row with this id (for update forms).
    public static func unique(_ table: String, _ column: String, ignoring id: Int) -> Rule {
        fatalError("NOT_IMPLEMENTED: database-validation.uniqueIgnoring")
    }

    /// The value must exist in table.column.
    public static func exists(_ table: String, _ column: String) -> Rule {
        fatalError("NOT_IMPLEMENTED: database-validation.exists")
    }
}
