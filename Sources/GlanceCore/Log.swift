import OSLog

/// glance's log, local to this Mac (`log show --predicate 'subsystem == "com.lockyc.glance"'`):
/// each failure with its cause, and which features are used. File names are private; causes,
/// counts and commands are public.
public enum Log {
    static let subsystem = "com.lockyc.glance"
    /// Folder and set listings that failed.
    public static let listing = Logger(subsystem: subsystem, category: "listing")
    /// Files that didn't decode, with the cause.
    public static let decode = Logger(subsystem: subsystem, category: "decode")
    /// Thumbnail lookups and cache writes that failed.
    public static let thumbnails = Logger(subsystem: subsystem, category: "thumbnails")
    /// glance links that couldn't be read, and update errors.
    public static let links = Logger(subsystem: subsystem, category: "links")
    /// What is used: each window opened and each command run.
    public static let usage = Logger(subsystem: subsystem, category: "usage")
}
