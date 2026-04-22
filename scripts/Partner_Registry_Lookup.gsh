import com.sap.gateway.ip.core.customdev.util.Message

def Message processData(Message message) {
    
    def messageLog = messageLogFactory.getMessageLog(message)
    
    try {
        def partnerGLN = message.getProperty("partnerID") as String
        
        messageLog.addAttachmentAsString("03_Partner_Lookup_Input", 
            "Looking up GLN: ${partnerGLN}", "text/plain")
        
        // ============================================
        // READ FROM PROPERTIES (Set by Content Modifiers)
        // Data comes from helper iFlows via HTTP
        // ============================================
        
        def standardPartnersCSV = message.getProperty("standardPartnersCSV") as String
        def premiumPartnersCSV = message.getProperty("premiumPartnersCSV") as String
        
        if (!standardPartnersCSV || !premiumPartnersCSV) {
            throw new Exception("Partner registry data not loaded from helper iFlows")
        }
        
        messageLog.addAttachmentAsString("DEBUG_Data_Source",
            """Data Source: Data Store via Helper iFlows ✓
Standard Partners CSV: ${standardPartnersCSV.length()} chars, ${standardPartnersCSV.split('\n').length} lines
Premium Partners CSV: ${premiumPartnersCSV.length()} chars, ${premiumPartnersCSV.split('\n').length} lines
Helper Endpoints Called: SUCCESS""", "text/plain")
        
        def partnerTier = "unknown"
        def companyName = ""
        def contactEmail = ""
        def slaHours = "24"
        def country = ""
        
        // ============================================
        // SEARCH IN STANDARD PARTNERS
        // ============================================
        
        def standardLines = standardPartnersCSV.split("\n")
        for (int i = 1; i < standardLines.length; i++) {
            def line = standardLines[i].trim()
            if (line.isEmpty()) continue
            
            def fields = line.split(",")
            if (fields.length < 5) continue
            
            def gln = fields[0].trim()
            
            if (gln == partnerGLN) {
                partnerTier = "standard"
                companyName = fields[1].trim()
                contactEmail = fields[2].trim()
                country = fields[3].trim()
                slaHours = "24"
                break
            }
        }
        
        // ============================================
        // SEARCH IN PREMIUM PARTNERS
        // ============================================
        
        if (partnerTier == "unknown") {
            def premiumLines = premiumPartnersCSV.split("\n")
            for (int i = 1; i < premiumLines.length; i++) {
                def line = premiumLines[i].trim()
                if (line.isEmpty()) continue
                
                def fields = line.split(",")
                if (fields.length < 6) continue
                
                def gln = fields[0].trim()
                
                if (gln == partnerGLN) {
                    partnerTier = "premium"
                    companyName = fields[1].trim()
                    contactEmail = fields[2].trim()
                    country = fields[3].trim()
                    slaHours = fields[4].trim()
                    break
                }
            }
        }
        
        // ============================================
        // SET PROPERTIES FOR ROUTING
        // ============================================
        
        message.setProperty("partnerTier", partnerTier)
        message.setProperty("companyName", companyName)
        message.setProperty("contactEmail", contactEmail)
        message.setProperty("slaHours", slaHours)
        message.setProperty("country", country)
        
        def resultLog = """Partner Lookup Results:
═══════════════════════════════════════
GLN: ${partnerGLN}
Tier: ${partnerTier}
Company: ${companyName}
Email: ${contactEmail}
Country: ${country}
SLA: ${slaHours} hours
Status: ${partnerTier == 'unknown' ? 'NOT REGISTERED - Routing to Pending' : 'ACTIVE'}
Data Source: Data Store (via Helper iFlows) ✓
═══════════════════════════════════════

Partner Data Retrieved From:
- Config_Get_Standard_Partners iFlow (HTTP GET)
- Config_Get_Premium_Partners iFlow (HTTP GET)
Both reading from Global Data Store: Partner_Registry
"""
        
        messageLog.addAttachmentAsString("04_Partner_Lookup_Result", resultLog, "text/plain")
        messageLog.setStringProperty("PartnerTier", partnerTier)
        messageLog.setStringProperty("CompanyName", companyName)
        messageLog.setStringProperty("DataSource", "Data Store via Helper iFlows")
        
        return message
        
    } catch (Exception e) {
        def errorLog = """CRITICAL ERROR - Partner Registry Lookup Failed
═══════════════════════════════════════
Error: ${e.getMessage()}

Possible causes:
1. Helper iFlows not deployed or not responding
2. Data Store entries (standard_partners, premium_partners) missing
3. Content Modifiers failed to save CSV to properties

Stack Trace:
${e.getStackTrace().collect { it.toString() }.join('\n')}
═══════════════════════════════════════"""
        
        messageLog.addAttachmentAsString("ERROR_Details", errorLog, "text/plain")
        message.setProperty("partnerTier", "unknown")
        throw e
    }
}
