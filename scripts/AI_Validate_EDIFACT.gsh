import com.sap.gateway.ip.core.customdev.util.Message
import groovy.json.JsonSlurper
import groovy.json.JsonOutput

def Message processData(Message message) {
    
    def messageLog = messageLogFactory.getMessageLog(message)
    
    try {
        // Get the raw EDIFACT message
        def edifactBody = message.getBody(String.class)
        
        // Get parsed properties for context
        def partnerID = message.getProperty("partnerID") as String
        def documentNumber = message.getProperty("documentNumber") as String
        def messageType = message.getProperty("messageType") as String
        
        messageLog.addAttachmentAsString("AI_Validation_Input", 
            """Starting AI Validation:
Partner: ${partnerID}
Document: ${documentNumber}
Type: ${messageType}
Message Length: ${edifactBody.length()} chars
""", "text/plain")
        
        // ============================================
        // CALL CLAUDE API FOR VALIDATION
        // ============================================
        
        def validationResult = callClaudeAPI(edifactBody, partnerID, messageType, messageLog)
        
        // Parse validation response
        def validationStatus = validationResult.status // "valid", "warnings", "errors"
        def validationScore = validationResult.score // 0-100
        def issues = validationResult.issues // Array of issues
        def recommendations = validationResult.recommendations // Array of suggestions
        
        // Set properties for routing/response
        message.setProperty("aiValidationStatus", validationStatus)
        message.setProperty("aiValidationScore", validationScore.toString())
        message.setProperty("aiValidationIssues", issues.size().toString())
        
        // Create detailed validation report
        def validationReport = buildValidationReport(
            validationStatus, 
            validationScore, 
            issues, 
            recommendations,
            partnerID,
            documentNumber
        )
        
        messageLog.addAttachmentAsString("AI_Validation_Report", validationReport, "text/plain")
        
        // Log to message properties
        messageLog.setStringProperty("AI_Validation", validationStatus.toUpperCase())
        messageLog.setStringProperty("AI_Score", "${validationScore}/100")
        
        return message
        
    } catch (Exception e) {
        def errorLog = """AI Validation Error:
${e.getMessage()}

Stack Trace:
${e.getStackTrace().collect { it.toString() }.join('\n')}

Note: Proceeding with manual validation fallback.
"""
        messageLog.addAttachmentAsString("AI_Validation_Error", errorLog, "text/plain")
        
        // Set fallback properties (don't block processing)
        message.setProperty("aiValidationStatus", "skipped")
        message.setProperty("aiValidationScore", "0")
        message.setProperty("aiValidationIssues", "0")
        
        return message
    }
}

def callClaudeAPI(String edifactMessage, String partnerID, String messageType, def messageLog) {
    
    // System prompt for EDIFACT validation
    def systemPrompt = """You are an expert EDIFACT message validator specializing in UN/EDIFACT D.96A standard.

Your task: Validate the provided EDIFACT message and return a detailed analysis.

Check for:
1. **Structural Integrity**
   - Valid segment structure (UNA, UNB, UNH, BGM, etc.)
   - Proper segment terminators and delimiters
   - Correct interchange/message headers and trailers
   - Segment count matches UNT/UNZ declarations

2. **Business Logic**
   - Dates are valid and logical (e.g., delivery date > order date)
   - Quantities are positive numbers
   - Prices are reasonable (no negative prices)
   - Required segments present for message type

3. **Data Quality**
   - GLN format correctness (13 digits, valid check digit)
   - Product codes follow standard format
   - Units of measure are valid (PCE, KGM, etc.)
   - Currency codes valid (EUR, USD, etc.)

4. **Best Practices**
   - Partner identification clear
   - Document references complete
   - Contact information present
   - Reasonable data values

Return ONLY a JSON object with this structure (no markdown, no explanations):
{
  "status": "valid|warnings|errors",
  "score": 85,
  "issues": [
    {
      "severity": "error|warning|info",
      "segment": "BGM",
      "field": "Document Number",
      "message": "Document number contains invalid characters",
      "recommendation": "Use alphanumeric characters only"
    }
  ],
  "recommendations": [
    "Add delivery date for better logistics planning",
    "Include buyer email for automated confirmations"
  ],
  "summary": "Message is structurally valid but has minor data quality issues"
}

Score Guide:
- 90-100: Excellent, production-ready
- 75-89: Good, minor improvements suggested
- 50-74: Fair, has warnings that should be addressed
- 0-49: Poor, critical errors present

Status Guide:
- "valid": No critical errors, message can be processed
- "warnings": Message is processable but has quality issues
- "errors": Critical issues that prevent processing
"""

    def userPrompt = """Please validate this EDIFACT ${messageType} message from partner ${partnerID}:

${edifactMessage}

Return validation results in the specified JSON format."""

    // Prepare Claude API request
    def apiUrl = "https://api.anthropic.com/v1/messages"
    
    def requestBody = [
        model: "claude-sonnet-4-20250514",
        max_tokens: 2000,
        temperature: 0.1,  // Low temperature for consistent validation
        system: systemPrompt,
        messages: [
            [
                role: "user",
                content: userPrompt
            ]
        ]
    ]
    
    def requestJson = JsonOutput.toJson(requestBody)
    
    // Make HTTP request (using Java HttpURLConnection since it's available in Groovy)
    def url = new URL(apiUrl)
    def connection = url.openConnection() as HttpURLConnection
    connection.setRequestMethod("POST")
    connection.setDoOutput(true)
    connection.setRequestProperty("Content-Type", "application/json")
    connection.setRequestProperty("anthropic-version", "2023-06-01")
    connection.setRequestProperty("x-api-key", System.getenv("ANTHROPIC_API_KEY") ?: "PLACEHOLDER_KEY")
    
    // Send request
    connection.outputStream.withWriter { writer ->
        writer.write(requestJson)
    }
    
    // Get response
    def responseCode = connection.responseCode
    
    if (responseCode == 200) {
        def responseText = connection.inputStream.text
        def jsonSlurper = new JsonSlurper()
        def apiResponse = jsonSlurper.parseText(responseText)
        
        // Extract validation JSON from Claude's response
        def validationJson = apiResponse.content[0].text
        
        // CRITICAL: Strip markdown code fences that Claude adds
        // Claude returns: ```json {...} ```
        // We need: {...}
        validationJson = validationJson
            .replaceAll("```json\\s*", "")  // Remove opening fence
            .replaceAll("```\\s*\$", "")     // Remove closing fence  
            .trim()                          // Clean whitespace
        
        // Parse validation results
        def validation = jsonSlurper.parseText(validationJson)
        
        messageLog.addAttachmentAsString("AI_API_Response", 
            """API Response Code: ${responseCode}
Validation Status: ${validation.status}
Score: ${validation.score}
Issues Found: ${validation.issues.size()}
""", "text/plain")
        
        return validation
        
    } else {
        def errorText = connection.errorStream?.text ?: "Unknown error"
        throw new Exception("Claude API returned ${responseCode}: ${errorText}")
    }
}

def buildValidationReport(String status, int score, List issues, List recommendations, String partnerID, String documentNumber) {
    
    def statusIcon = status == "valid" ? "✅" : (status == "warnings" ? "⚠️" : "❌")
    def scoreEmoji = score >= 90 ? "🌟" : (score >= 75 ? "👍" : (score >= 50 ? "🔔" : "🚨"))
    
    def report = """
═══════════════════════════════════════════════════════════
  AI-POWERED EDIFACT VALIDATION REPORT
═══════════════════════════════════════════════════════════

Document: ${documentNumber}
Partner: ${partnerID}
Validation Status: ${statusIcon} ${status.toUpperCase()}
Quality Score: ${scoreEmoji} ${score}/100

═══════════════════════════════════════════════════════════
  VALIDATION RESULTS
═══════════════════════════════════════════════════════════
"""

    if (issues.isEmpty()) {
        report += "\n✅ No issues found! Message is production-ready.\n"
    } else {
        // Group by severity
        def errors = issues.findAll { it.severity == "error" }
        def warnings = issues.findAll { it.severity == "warning" }
        def infos = issues.findAll { it.severity == "info" }
        
        if (errors.size() > 0) {
            report += "\n❌ ERRORS (${errors.size()}):\n"
            errors.eachWithIndex { issue, idx ->
                report += "\n${idx + 1}. ${issue.segment} - ${issue.field}\n"
                report += "   Problem: ${issue.message}\n"
                report += "   Fix: ${issue.recommendation}\n"
            }
        }
        
        if (warnings.size() > 0) {
            report += "\n⚠️  WARNINGS (${warnings.size()}):\n"
            warnings.eachWithIndex { issue, idx ->
                report += "\n${idx + 1}. ${issue.segment} - ${issue.field}\n"
                report += "   Issue: ${issue.message}\n"
                report += "   Suggestion: ${issue.recommendation}\n"
            }
        }
        
        if (infos.size() > 0) {
            report += "\nℹ️  INFORMATION (${infos.size()}):\n"
            infos.eachWithIndex { issue, idx ->
                report += "\n${idx + 1}. ${issue.message}\n"
            }
        }
    }
    
    if (recommendations && recommendations.size() > 0) {
        report += """

═══════════════════════════════════════════════════════════
  RECOMMENDATIONS FOR IMPROVEMENT
═══════════════════════════════════════════════════════════
"""
        recommendations.eachWithIndex { rec, idx ->
            report += "\n${idx + 1}. ${rec}\n"
        }
    }
    
    report += """

═══════════════════════════════════════════════════════════
  VALIDATION SUMMARY
═══════════════════════════════════════════════════════════

Overall Assessment: ${status == "valid" ? "PASS - Message can be processed" : (status == "warnings" ? "CONDITIONAL - Review warnings before processing" : "FAIL - Critical errors must be fixed")}

Quality Score: ${score}/100
- Structure: ${score >= 50 ? "PASS" : "FAIL"}
- Business Logic: ${score >= 70 ? "PASS" : "CHECK"}
- Data Quality: ${score >= 80 ? "EXCELLENT" : (score >= 60 ? "GOOD" : "NEEDS IMPROVEMENT")}

Powered by Claude AI (Anthropic Sonnet 4)
Validation Engine Version: 1.0
═══════════════════════════════════════════════════════════
"""
    
    return report
}
