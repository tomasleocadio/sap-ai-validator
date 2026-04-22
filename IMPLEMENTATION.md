# Implementation Guide

## Prerequisites

- SAP BTP Trial or Enterprise account
- SAP Cloud Integration tenant access
- Anthropic API account (for AI validation feature)
- Basic understanding of EDIFACT, HTTP/REST, and Groovy scripting

## Deployment

### 1. Import Integration Flows

Import the four integration flows from the `iflows/` directory in the following order:

1. `Config_Get_Standard_Partners.zip` - Configuration service for standard partners
2. `Config_Get_Premium_Partners.zip` - Configuration service for premium partners  
3. `Admin_Upload_Partner_Registry.zip` - Partner management interface
4. `Inbound_EDIFACT_ORDERS_Parser.zip` - Main message processing flow

### 2. Configure Data Stores

Create a Global Data Store named `Partner_Registry` with 365-day retention:

```
Monitor → Manage Stores → Data Stores → Create
Name: Partner_Registry
Visibility: Global
Retention: 365 days
```

Local Data Stores (`B2B_Standard_Messages`, `B2B_Premium_Messages`, `Pending_Partners`) are created automatically on first use.

### 3. Upload Partner Configuration

Upload partner registries using the admin API:

```bash
# Standard partners
curl -X POST "https://{tenant}/http/b2b/admin/upload-partners?partnerType=standard" \
  -H "Content-Type: text/plain" \
  -u {user}:{password} \
  --data-binary @config/standard_partners.csv

# Premium partners  
curl -X POST "https://{tenant}/http/b2b/admin/upload-partners?partnerType=premium" \
  -H "Content-Type: text/plain" \
  -u {user}:{password} \
  --data-binary @config/premium_partners.csv
```

### 4. AI Validation Setup (Optional)

To enable AI-powered validation:

1. Obtain Anthropic API key from https://console.anthropic.com
2. In the main integration flow script `AI_Validate_EDIFACT.gsh`, replace the placeholder API key with your actual key (line ~180)
3. Redeploy the main integration flow

Cost: ~$0.005 per message validation. Free tier includes $5 credit (~1,000 validations).

## Testing

### Standard Partner Test

```bash
curl -X POST "https://{tenant}/http/b2b/inbound/edifact/orders" \
  -H "Content-Type: text/plain" \
  -u {user}:{password} \
  --data-binary @test-data/standard-partner-test.edi
```

Expected response:
```json
{
  "status": "SUCCESS",
  "partner": "Legacy Partner One",
  "tier": "standard",
  "sla": "24 hours",
  "aiValidation": {
    "status": "valid",
    "score": 92,
    "issuesFound": 0
  }
}
```

### Premium Partner Test

```bash
curl -X POST "https://{tenant}/http/b2b/inbound/edifact/orders" \
  -H "Content-Type: text/plain" \
  -u {user}:{password} \
  --data-binary @test-data/premium-partner-test.edi
```

Expected: HTTP 200, tier="premium", sla="2 hours"

### Unknown Partner Test

```bash
curl -X POST "https://{tenant}/http/b2b/inbound/edifact/orders" \
  -H "Content-Type: text/plain" \
  -u {user}:{password} \
  --data-binary @test-data/unknown-partner-test.edi
```

Expected: HTTP 202, status="PENDING_REVIEW", registration URL provided

## Monitoring

View message logs and validation reports:

```
Monitor → Monitor Messages → Select message → Attachments tab
```

Key attachments:
- `AI_Validation_Report` - Detailed validation results with recommendations
- `Partner_Lookup_Result` - Partner tier determination logic
- `DEBUG_Data_Source` - Confirmation of Data Store access

## Production Considerations

### Security
- Replace hardcoded API key with secure parameter reference
- Implement IP whitelisting for admin endpoints
- Enable audit logging for partner registry modifications
- Configure TLS 1.2+ for all HTTP communications

### Performance
- Current design supports 10-100 partners with <1,000 messages/day
- For 1,000+ partners: implement caching layer (Redis/Memcached)
- For 10,000+ messages/day: consider async processing with message queuing

### Cost Management
- AI validation: $5/month for 1,000 messages
- Monitor Anthropic API usage at https://console.anthropic.com
- Set up billing alerts at $10, $50, $100 thresholds

### Data Retention
- Partner_Registry: 365 days (configuration data)
- B2B_Standard_Messages: 30 days (archival compliance)
- B2B_Premium_Messages: 90 days (extended archival for premium tier)
- Pending_Partners: 90 days (onboarding review queue)

## Troubleshooting

### "Partner registry data not loaded"
- Verify helper integration flows are deployed and started
- Check Data Store `Partner_Registry` has entries `standard_partners` and `premium_partners`
- Test helper endpoints directly: GET /b2b/config/partners/standard

### "AI Validation skipped"
- Check message log for `AI_Validation_Error` attachment
- Verify API key is configured and valid
- Confirm network access to api.anthropic.com (port 443)

### Router expression errors
- Verify router conditions use "Simple" expression type (not XML)
- Check property names match exactly: `${property.partnerTier}`
- Ensure Content Modifiers set Exchange Properties, not headers

## Architecture

See [ARCHITECTURE.md](ARCHITECTURE.md) for:
- Detailed component diagrams
- Data flow sequences
- Design decision rationale
- Scalability considerations
- Technology stack specifications
