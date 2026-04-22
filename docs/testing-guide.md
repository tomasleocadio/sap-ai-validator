# Testing Guide

Comprehensive test scenarios for the SAP B2B Integration Gateway.

## Test Environment Setup

### Prerequisites

- All iFlows deployed and started
- Partner data uploaded to Data Store
- cURL or Postman configured with credentials

### Environment Variables

Set these for easier testing:

```bash
export BASE_URL="https://YOUR-TENANT/http"
export USERNAME="your-username"
export PASSWORD="your-password"
```

---

## Phase 1: Helper iFlow Tests

Verify configuration services are working.

### Test 1.1: Get Standard Partners

**Objective:** Verify helper iFlow reads from Data Store

```bash
curl -X GET "${BASE_URL}/b2b/config/partners/standard" \
  -u ${USERNAME}:${PASSWORD}
```

**Expected Response:**
```
GLN,CompanyName,ContactEmail,Country,Status
5412345000013,Acme Distribution,orders@acme.com,DE,ACTIVE
5412345000020,Beta Logistics,b2b@beta.de,DE,ACTIVE
5412345000037,Gamma Retail,edi@gamma.nl,NL,ACTIVE
SENDER001,Legacy Partner One,legacy1@test.com,PT,ACTIVE
SENDER002,Legacy Partner Two,legacy2@test.com,PT,ACTIVE
```

✅ **Success Criteria:**
- HTTP 200 OK
- Raw CSV text returned
- Contains header row + data rows
- All 5 partners visible

---

### Test 1.2: Get Premium Partners

```bash
curl -X GET "${BASE_URL}/b2b/config/partners/premium" \
  -u ${USERNAME}:${PASSWORD}
```

**Expected Response:**
```
GLN,CompanyName,ContactEmail,Country,SLA_Hours,Status
5412345000044,Premium Corp,integration@premium.com,BE,2,ACTIVE
5412345000051,Elite Trading,b2b@elite.fr,FR,1,ACTIVE
PREMIUM001,Premium Partner One,premium1@test.com,PT,2,ACTIVE
PREMIUM002,Premium Partner Two,premium2@test.com,PT,2,ACTIVE
```

✅ **Success Criteria:**
- HTTP 200 OK
- CSV with SLA_Hours column
- All 4 premium partners visible

---

## Phase 2: Main Flow - Standard Partner

Test standard tier routing with 24-hour SLA.

### Test 2.1: Standard Partner (SENDER001)

```bash
curl -X POST "${BASE_URL}/b2b/inbound/edifact/orders" \
  -H "Content-Type: text/plain" \
  -u ${USERNAME}:${PASSWORD} \
  --data-binary @test-data/standard-partner-test.edi
```

**Expected Response:**
```json
{
  "status": "SUCCESS",
  "messageId": "TEST001",
  "partner": "Legacy Partner One",
  "partnerGLN": "SENDER001",
  "tier": "standard",
  "sla": "24 hours",
  "country": "PT",
  "email": "legacy1@test.com",
  "processingTimestamp": "2026-04-22T...",
  "dataStoreRetention": "30 days",
  "message": "EDIFACT ORDERS processed and stored successfully"
}
```

✅ **Success Criteria:**
- HTTP 200 OK
- `tier`: "standard"
- `sla`: "24 hours"
- `partner`: "Legacy Partner One"
- Message stored in B2B_Standard_Messages (30-day retention)

---

### Test 2.2: Verify Message Log

1. **Navigate to:** Monitor → Monitor Messages
2. **Find message:** Search by Message ID "TEST001"
3. **Click message** → View attachments

**Expected Attachments:**

| Attachment | Content |
|-----------|---------|
| 01_Raw_EDIFACT | Original UNB segment with SENDER001 |
| 02_Parsed_Properties | partnerID=SENDER001, documentNumber=TEST001 |
| 03_Partner_Lookup_Input | "Looking up GLN: SENDER001" |
| DEBUG_Data_Source | "Data Source: Data Store via Helper iFlows ✓" |
| 04_Partner_Lookup_Result | GLN: SENDER001, Tier: standard, Company: Legacy Partner One, SLA: 24 hours |
| 05_Final_Metadata | tier=standard, retention=30 days |

✅ **Critical Check:**
- `DEBUG_Data_Source` must show "Data Store via Helper iFlows ✓"
- Proves data came from Data Store, not embedded fallback

---

### Test 2.3: Verify Data Store Entry

1. **Navigate to:** Monitor → Manage Stores → Data Stores
2. **Click:** B2B_Standard_Messages
3. **Find entry:** TEST001

✅ **Success Criteria:**
- Entry exists with ID "TEST001"
- Contains full EDIFACT message
- Retention: 30 days
- Status: Completed

---

## Phase 3: Main Flow - Premium Partner

Test premium tier routing with 2-hour SLA.

### Test 3.1: Premium Partner (PREMIUM001)

```bash
curl -X POST "${BASE_URL}/b2b/inbound/edifact/orders" \
  -H "Content-Type: text/plain" \
  -u ${USERNAME}:${PASSWORD} \
  --data-binary @test-data/premium-partner-test.edi
```

**Expected Response:**
```json
{
  "status": "SUCCESS",
  "messageId": "PREM001",
  "partner": "Premium Partner One",
  "partnerGLN": "PREMIUM001",
  "tier": "premium",
  "sla": "2 hours",
  "country": "PT",
  "email": "premium1@test.com",
  "processingTimestamp": "2026-04-22T...",
  "dataStoreRetention": "90 days",
  "priorityProcessing": true,
  "message": "EDIFACT ORDERS processed with premium priority"
}
```

✅ **Success Criteria:**
- HTTP 200 OK
- `tier`: "premium"
- `sla`: **"2 hours"** (NOT 24!)
- `priorityProcessing`: true
- Message stored in B2B_Premium_Messages (90-day retention)

---

### Test 3.2: Verify Premium Message Log

**Check 04_Partner_Lookup_Result attachment:**
```
Tier: premium
Company: Premium Partner One
SLA: 2 hours  ← CRITICAL: Must be 2, not 24!
Data Source: Data Store (via Helper iFlows) ✓
```

---

### Test 3.3: Verify Premium Data Store

1. **Monitor → Data Stores → B2B_Premium_Messages**
2. **Find entry:** PREM001
3. **Verify:** 90-day retention

---

## Phase 4: Main Flow - Unknown Partner

Test pending review workflow for unregistered partners.

### Test 4.1: Unknown Partner (UNKNOWN999)

```bash
curl -X POST "${BASE_URL}/b2b/inbound/edifact/orders" \
  -H "Content-Type: text/plain" \
  -u ${USERNAME}:${PASSWORD} \
  --data-binary @test-data/unknown-partner-test.edi
```

**Expected Response:**
```json
{
  "status": "PENDING_REVIEW",
  "messageId": "UNK001",
  "partnerGLN": "UNKNOWN999",
  "tier": "unknown",
  "message": "Partner not registered. Message stored for manual review.",
  "registrationUrl": "https://b2b-portal.com/register?gln=UNKNOWN999",
  "contactEmail": "onboarding@company.com",
  "referenceId": "UNKNOWN999_UNKNOWN_TEST_001_...",
  "note": "Your message has been received and will be processed after partner registration is completed."
}
```

✅ **Success Criteria:**
- **HTTP 202 Accepted** (not 200!)
- `status`: "PENDING_REVIEW"
- `tier`: "unknown"
- Registration URL provided
- Message stored in Pending_Partners (90-day retention)

---

### Test 4.2: Verify Pending Data Store

1. **Monitor → Data Stores → Pending_Partners**
2. **Find entry:** UNK001
3. **Verify:** Contains full EDIFACT for later processing

---

## Phase 5: Dynamic Configuration Update

**THE COOLEST TEST!** Add partner without redeploying.

### Test 5.1: Add New Partner via Admin API

```bash
# Create new CSV with additional partner
curl -X POST "${BASE_URL}/b2b/admin/upload-partners?partnerType=standard" \
  -H "Content-Type: text/plain" \
  -u ${USERNAME}:${PASSWORD} \
  --data 'GLN,CompanyName,ContactEmail,Country,Status
5412345000013,Acme Distribution,orders@acme.com,DE,ACTIVE
5412345000020,Beta Logistics,b2b@beta.de,DE,ACTIVE
5412345000037,Gamma Retail,edi@gamma.nl,NL,ACTIVE
SENDER001,Legacy Partner One,legacy1@test.com,PT,ACTIVE
SENDER002,Legacy Partner Two,legacy2@test.com,PT,ACTIVE
NEWPARTNER123,New Company Inc,orders@newcompany.com,ES,ACTIVE'
```

**Expected Response:**
```json
{
  "status": "SUCCESS",
  "message": "Partner registry uploaded successfully",
  "partnerType": "standard",
  "entryId": "standard_partners",
  "uploadTimestamp": "2026-04-22T..."
}
```

---

### Test 5.2: Verify Data Store Update

1. **Monitor → Data Stores → Partner_Registry**
2. **Click:** standard_partners
3. **Download and open**
4. **Verify:** NEWPARTNER123 is present (6 partners total)

---

### Test 5.3: Test New Partner IMMEDIATELY (No Redeployment!)

**CRITICAL:** Test within 30 seconds of upload - proves no redeployment needed!

```bash
curl -X POST "${BASE_URL}/b2b/inbound/edifact/orders" \
  -H "Content-Type: text/plain" \
  -u ${USERNAME}:${PASSWORD} \
  --data 'UNA:+.? '\''
UNB+UNOC:3+NEWPARTNER123:14+RECEIVER001:14+260422:1600+NEW001+++++EANCOM'\''
UNH+1+ORDERS:D:96A:UN:EAN008'\''
BGM+220+DYNAMIC_UPDATE_TEST+9'\''
DTM+137:20260422:102'\''
NAD+BY+BUYER001::92'\''
NAD+SU+NEWPARTNER123::92'\''
LIN+1++PRODUCT-XYZ:EN'\''
QTY+21:100:PCE'\''
UNT+8+1'\''
UNZ+1+NEW001'\'''
```

**Expected Response:**
```json
{
  "status": "SUCCESS",
  "messageId": "NEW001",
  "partner": "New Company Inc",  ← RECOGNIZED IMMEDIATELY!
  "partnerGLN": "NEWPARTNER123",
  "tier": "standard",
  "sla": "24 hours",
  "country": "ES"
}
```

✅ **SUCCESS CRITERIA (THE BIG ONE!):**
- ✅ Partner recognized WITHOUT redeploying main iFlow
- ✅ Routed to Standard tier
- ✅ Company name: "New Company Inc"
- ✅ Country: "ES"
- ✅ **Proves dynamic configuration works!** 🎉

---

## Phase 6: Error Handling Tests

### Test 6.1: Malformed EDIFACT

```bash
curl -X POST "${BASE_URL}/b2b/inbound/edifact/orders" \
  -H "Content-Type: text/plain" \
  -u ${USERNAME}:${PASSWORD} \
  --data 'This is not valid EDIFACT at all!'
```

**Expected:**
- HTTP 400 or 500
- Error message about invalid EDIFACT format

---

### Test 6.2: Missing Partner ID

```bash
# EDIFACT with empty sender qualifier
curl -X POST "${BASE_URL}/b2b/inbound/edifact/orders" \
  -H "Content-Type: text/plain" \
  -u ${USERNAME}:${PASSWORD} \
  --data 'UNA:+.? '\''
UNB+UNOC:3+:14+RECEIVER001:14+260422:1620+BAD001+++++EANCOM'\''
UNH+1+ORDERS:D:96A:UN:EAN008'\''
BGM+220+NO_SENDER_TEST+9'\''
UNT+3+1'\''
UNZ+1+BAD001'\'''
```

**Expected:**
- Routes to "unknown" tier (GLN is empty)
- 202 Accepted with pending review message

---

### Test 6.3: Unauthorized Access

```bash
# Call without credentials
curl -X POST "${BASE_URL}/b2b/inbound/edifact/orders" \
  -H "Content-Type: text/plain" \
  --data-binary @test-data/standard-partner-test.edi
```

**Expected:**
- HTTP 401 Unauthorized
- WWW-Authenticate header present

---

## Test Summary Checklist

After completing all tests, verify:

### Data Store Contents

- [ ] Partner_Registry: 2 entries (standard_partners, premium_partners)
- [ ] B2B_Standard_Messages: 2+ entries (TEST001, NEW001)
- [ ] B2B_Premium_Messages: 1+ entry (PREM001)
- [ ] Pending_Partners: 1+ entry (UNK001)

### Message Logs

- [ ] All show "Data Source: Data Store via Helper iFlows ✓"
- [ ] Standard messages: tier=standard, sla="24 hours"
- [ ] Premium messages: tier=premium, sla="2 hours"
- [ ] Unknown messages: tier=unknown, status=PENDING_REVIEW

### Dynamic Update

- [ ] New partner added via admin API
- [ ] Partner immediately recognized (no redeployment)
- [ ] Routed correctly to appropriate tier

---

## Performance Benchmarks

Run these tests to measure system performance:

### Test: End-to-End Latency

```bash
# Use time command
time curl -X POST "${BASE_URL}/b2b/inbound/edifact/orders" \
  -H "Content-Type: text/plain" \
  -u ${USERNAME}:${PASSWORD} \
  --data-binary @test-data/standard-partner-test.edi
```

**Target:** < 2 seconds total time

---

### Test: Concurrent Messages

```bash
# Send 10 messages concurrently
for i in {1..10}; do
  curl -X POST "${BASE_URL}/b2b/inbound/edifact/orders" \
    -H "Content-Type: text/plain" \
    -u ${USERNAME}:${PASSWORD} \
    --data-binary @test-data/standard-partner-test.edi &
done
wait
```

**Target:** All complete successfully within 10 seconds

---

## Troubleshooting Test Failures

### Issue: "Data Source: Embedded Fallback" in logs

**Cause:** Helper iFlows not responding or Data Store empty

**Fix:**
1. Test helper endpoints directly (GET /config/partners/standard)
2. Check Data Store has entries
3. Verify helper iFlows are "Started"
4. Check for HTTP errors in message log

---

### Issue: Wrong SLA (24h instead of 2h for premium)

**Cause:** Partner lookup finding partner in standard CSV instead of premium

**Fix:**
1. Check premium_partners.csv has correct GLN
2. Verify CSV uploaded to Data Store (admin API)
3. Test helper iFlow: GET /config/partners/premium
4. Check Groovy script searches premium CSV after standard

---

### Issue: HTTP 500 "Router expression error"

**Cause:** Router using wrong expression type

**Fix:**
1. Open main iFlow → Edit
2. Click Premium route → Processing tab
3. Expression Type: Change to **Simple** (not XML)
4. Condition: `${property.partnerTier} = 'premium'`
5. Save & Deploy

---

## Test Data Files

All test files are in `test-data/` directory:

- `standard-partner-test.edi` - SENDER001 test
- `premium-partner-test.edi` - PREMIUM001 test
- `unknown-partner-test.edi` - UNKNOWN999 test

You can create your own by copying and modifying the GLN in the UNB segment.

---

## Automated Testing (Optional)

Create a shell script to run all tests:

```bash
#!/bin/bash
# test-all.sh

echo "Testing Standard Partner..."
curl -X POST "${BASE_URL}/b2b/inbound/edifact/orders" \
  -u ${USERNAME}:${PASSWORD} \
  --data-binary @test-data/standard-partner-test.edi

echo "Testing Premium Partner..."
curl -X POST "${BASE_URL}/b2b/inbound/edifact/orders" \
  -u ${USERNAME}:${PASSWORD} \
  --data-binary @test-data/premium-partner-test.edi

echo "Testing Unknown Partner..."
curl -X POST "${BASE_URL}/b2b/inbound/edifact/orders" \
  -u ${USERNAME}:${PASSWORD} \
  --data-binary @test-data/unknown-partner-test.edi

echo "All tests complete!"
```

---

## Next Steps

After successful testing:

1. **Document results** - Screenshot message logs
2. **Export iFlows** - Download as .zip for backup
3. **Create README** - Document your specific configuration
4. **Share knowledge** - Write blog post or tutorial

---

## Support

For test failures or questions:
- Review [ARCHITECTURE.md](../ARCHITECTURE.md)
- Check SAP CPI Message Monitor logs
- Open GitHub issue with test details
