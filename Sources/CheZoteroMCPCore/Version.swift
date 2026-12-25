/// The version of this program: the MCP server reports it, `CheZoteroMCP --version` prints it, and requests send it.
public enum CheZoteroMCPVersion {
    public static let current = "1.19.0"
    static let userAgent = "che-zotero-mcp/\(current)"
}
