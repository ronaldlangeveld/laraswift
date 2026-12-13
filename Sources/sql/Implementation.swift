import Foundation

/// Encodes an Encodable struct into column values.
public func encodeColumns<T: Encodable>(_ value: T) throws(SQLError) -> [String: SQLValue] {
    fatalError("NOT_IMPLEMENTED: sql.encodeColumns")
}

extension SQLValue {

    /// A SQLValue is its own binding.
    public var sqlValue: SQLValue {
        fatalError("NOT_IMPLEMENTED: sql.sqlValueSelf")
    }
}

extension Int {

    /// Int as a binding.
    public var sqlValue: SQLValue {
        fatalError("NOT_IMPLEMENTED: sql.sqlValueInt")
    }
}

extension String {

    /// String as a binding.
    public var sqlValue: SQLValue {
        fatalError("NOT_IMPLEMENTED: sql.sqlValueString")
    }
}

extension Bool {

    /// Bool as a binding.
    public var sqlValue: SQLValue {
        fatalError("NOT_IMPLEMENTED: sql.sqlValueBool")
    }
}

extension Double {

    /// Double as a binding.
    public var sqlValue: SQLValue {
        fatalError("NOT_IMPLEMENTED: sql.sqlValueDouble")
    }
}

extension Date {

    /// Date as a binding.
    public var sqlValue: SQLValue {
        fatalError("NOT_IMPLEMENTED: sql.sqlValueDate")
    }
}

extension UUID {

    /// UUID as a binding.
    public var sqlValue: SQLValue {
        fatalError("NOT_IMPLEMENTED: sql.sqlValueUUID")
    }
}

extension Decimal {

    /// Decimal as a binding.
    public var sqlValue: SQLValue {
        fatalError("NOT_IMPLEMENTED: sql.sqlValueDecimal")
    }
}

extension SQLDialect {

    /// The placeholder for the binding at a 1-based index.
    public func placeholder(_ index: Int) -> String {
        fatalError("NOT_IMPLEMENTED: sql.placeholder")
    }

    /// Quotes a table or column name.
    public func quote(_ identifier: String) -> String {
        fatalError("NOT_IMPLEMENTED: sql.quote")
    }

    /// Turns SQL with ? placeholders into the dialect form.
    public func compile(_ statement: SQLStatement) throws(SQLError) -> SQLStatement {
        fatalError("NOT_IMPLEMENTED: sql.compile")
    }

    /// The statement that starts a transaction.
    public var beginTransaction: String {
        fatalError("NOT_IMPLEMENTED: sql.beginTransaction")
    }
}

/// One result row: column names and values in result order.
public struct SQLRow: Equatable, Sendable {
    // stored properties

    /// A row (drivers make rows).
    public init(columns: [String], values: [SQLValue]) {
        fatalError("NOT_IMPLEMENTED: sql.makeRow")
    }

    /// The column names in result order.
    public var columns: [String] {
        fatalError("NOT_IMPLEMENTED: sql.rowColumns")
    }

    /// The value of one column.
    public func value(_ column: String) -> SQLValue? {
        fatalError("NOT_IMPLEMENTED: sql.rowValue")
    }

    /// Decodes the row into a Decodable type.
    public func decode<T: Decodable>(_ type: T.Type) throws(SQLError) -> T {
        fatalError("NOT_IMPLEMENTED: sql.decodeRow")
    }
}
