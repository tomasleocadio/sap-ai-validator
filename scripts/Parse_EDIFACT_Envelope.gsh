import com.sap.gateway.ip.core.customdev.util.Message

def Message processData(Message message) {
    
    def messageLog = messageLogFactory.getMessageLog(message)
    
    try {
        // Get the raw EDIFACT message
        def edifactBody = message.getBody(String.class)
        
        messageLog.addAttachmentAsString("01_Raw_EDIFACT", edifactBody, "text/plain")
        
        // Initialize variables
        def partnerID = ""
        def documentNumber = ""
        def messageType = ""
        
        // Split EDIFACT into segments
        def segments = edifactBody.split("'")
        
        // Parse UNB segment (Interchange header) for Partner ID
        segments.each { segment ->
            if (segment.trim().startsWith("UNB")) {
                def unbFields = segment.split("\\+")
                if (unbFields.length > 2) {
                    // UNB+UNOC:3+SENDER001:14+RECEIVER001:14...
                    // Field 2 is sender (index 2)
                    def senderField = unbFields[2]
                    def senderParts = senderField.split(":")
                    partnerID = senderParts[0]  // Extract GLN before qualifier
                }
            }
            
            // Parse UNH segment (Message header) for Message Type
            if (segment.trim().startsWith("UNH")) {
                def unhFields = segment.split("\\+")
                if (unhFields.length > 2) {
                    // UNH+1+ORDERS:D:96A:UN:EAN008
                    // Field 2 is message type
                    def messageTypeField = unhFields[2]
                    def messageTypeParts = messageTypeField.split(":")
                    messageType = messageTypeParts[0]  // ORDERS
                }
            }
            
            // Parse BGM segment (Beginning of message) for Document Number
            if (segment.trim().startsWith("BGM")) {
                def bgmFields = segment.split("\\+")
                if (bgmFields.length > 2) {
                    // BGM+220+DOCUMENT_NUMBER+9
                    // Field 2 is document number
                    documentNumber = bgmFields[2]
                }
            }
        }
        
        // Set properties for use in subsequent steps
        message.setProperty("partnerID", partnerID)
        message.setProperty("documentNumber", documentNumber)
        message.setProperty("messageType", messageType)
        
        // Create log attachment with parsed properties
        def parsedLog = """Parsed EDIFACT Properties:
Partner ID (GLN): ${partnerID}
Document Number: ${documentNumber}
Message Type: ${messageType}
"""
        
        messageLog.addAttachmentAsString("02_Parsed_Properties", parsedLog, "text/plain")
        
        // Set headers for message log
        messageLog.setStringProperty("Partner", partnerID)
        messageLog.setStringProperty("DocumentNumber", documentNumber)
        messageLog.setStringProperty("MessageType", messageType)
        
        return message
        
    } catch (Exception e) {
        def errorLog = "ERROR parsing EDIFACT: ${e.getMessage()}\n${e.getStackTrace().collect { it.toString() }.join('\n')}"
        messageLog.addAttachmentAsString("ERROR_Parse_EDIFACT", errorLog, "text/plain")
        throw e
    }
}
