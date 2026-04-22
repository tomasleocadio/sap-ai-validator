import com.sap.gateway.ip.core.customdev.util.Message

def Message processData(Message message) {
    
    def messageLog = messageLogFactory.getMessageLog(message)
    
    try {
        // Get the full query string from CamelHttpQuery header
        // Example: "partnerType=standard" or "partnerType=premium"
        def queryString = message.getHeader("CamelHttpQuery", String.class)
        
        // Default value
        def partnerType = ""
        
        if (queryString) {
            // Parse query string: "partnerType=standard" or "partnerType=standard&other=value"
            queryString.split("&").each { param ->
                def parts = param.split("=")
                if (parts.length == 2 && parts[0] == "partnerType") {
                    partnerType = parts[1]
                }
            }
        }
        
        // Set properties for Data Store Write
        message.setProperty("partnerType", partnerType)
        message.setProperty("entryId", "${partnerType}_partners")
        message.setProperty("uploadTimestamp", new Date().format("yyyy-MM-dd'T'HH:mm:ss'Z'"))
        
        // Debug logging
        messageLog.addAttachmentAsString("DEBUG_Query_Parsing", 
            """Query String: ${queryString}
Extracted partnerType: ${partnerType}
Entry ID: ${partnerType}_partners
Upload Timestamp: ${message.getProperty("uploadTimestamp")}
""", "text/plain")
        
        return message
        
    } catch (Exception e) {
        def errorLog = "ERROR parsing query parameters: ${e.getMessage()}\n${e.getStackTrace().collect { it.toString() }.join('\n')}"
        messageLog.addAttachmentAsString("ERROR_Query_Parse", errorLog, "text/plain")
        throw e
    }
}
