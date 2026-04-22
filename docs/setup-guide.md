# Setup Guide

This guide walks you through deploying the SAP B2B Integration Gateway from scratch.

## Prerequisites

### SAP BTP Account

- SAP BTP Trial or Enterprise account
- Access to SAP Cloud Integration tenant
- User with Integration Developer role

### Local Tools

- cURL or Postman for testing
- Text editor for viewing/editing files
- Git (for cloning this repository)

---

## Step 1: Clone Repository

```bash
git clone https://github.com/YOUR_USERNAME/sap-b2b-gateway.git
cd sap-b2b-gateway
```

---

## Step 2: Export iFlows from Your Tenant

**Important:** The `iflows/` directory contains placeholder files. You must export the actual iFlows from your SAP CPI tenant.

### 2.1: Build the iFlows in Your Tenant

Follow the architecture in [ARCHITECTURE.md](../ARCHITECTURE.md) to create the 4 iFlows:

1. **Inbound_EDIFACT_ORDERS_Parser** - Main processing flow
2. **Admin_Upload_Partner_Registry** - Partner upload interface
3. **Config_Get_Standard_Partners** - Standard partners config service
4. **Config_Get_Premium_Partners** - Premium partners config service

### 2.2: Export Each iFlow

For each iFlow:

1. Navigate to: **Design → Integrations and APIs → [Your Package]**
2. Find the iFlow in the artifacts list
3. Click the **three dots (...)** menu
4. Select **Download**
5. Save to `iflows/` directory in this project

---

## Step 3: Create Package in SAP CPI

1. **Navigate to:** Design → Integrations and APIs
2. **Click:** Create → Package
3. **Fill in:**
   - Name: `B2B_Gateway_Demo`
   - Description: `B2B Integration Gateway with dynamic partner management`
   - Short Description: `B2B Gateway`
4. **Click:** Save

---

## Step 4: Import iFlows

### 4.1: Import Helper iFlows First

1. **Open your package** (B2B_Gateway_Demo)
2. **Click:** Add → Integration Flow → Upload
3. **Select:** `Config_Get_Standard_Partners.zip`
4. **Repeat for:** `Config_Get_Premium_Partners.zip`

### 4.2: Import Admin iFlow

1. **Upload:** `Admin_Upload_Partner_Registry.zip`

### 4.3: Import Main iFlow

1. **Upload:** `Inbound_EDIFACT_ORDERS_Parser.zip`

---

## Step 5: Configure Data Stores

### 5.1: Create Global Data Store

1. **Navigate to:** Monitor → Manage Stores → Data Stores
2. **Click:** Create
3. **Fill in:**
   - Data Store Name: `Partner_Registry`
   - Visibility: **Global** (critical!)
4. **Click:** Deploy

### 5.2: Verify Local Data Stores

The main iFlow creates these automatically when first used:
- `B2B_Standard_Messages` (Local, 30d)
- `B2B_Premium_Messages` (Local, 90d)
- `Pending_Partners` (Local, 90d)

No manual creation needed.

---

## Step 6: Create Security Credentials

### 6.1: Create User Credentials

1. **Navigate to:** Monitor → Integrations and APIs → Manage Security
2. **Tab:** Security Material
3. **Click:** Create → User Credentials
4. **Fill in:**
   - Name: `tomas_credentials` (or your preferred name)
   - Description: `Credentials for internal iFlow communication`
   - User: `your-sap-cpi-username`
   - Password: `your-sap-cpi-password`
   - Repeat Password: `your-sap-cpi-password`
5. **Click:** Deploy

### 6.2: Update Main iFlow HTTP Adapters

1. **Open main iFlow in Edit mode**
2. **For each HTTP Receiver** (standard and premium helpers):
   - Connection tab
   - Authentication: `Basic`
   - Credential Name: `tomas_credentials` (or your name from 6.1)
3. **Save and Deploy**

**Note:** Alternatively, you can set Authentication to "None" for internal calls within same tenant.

---

## Step 7: Deploy All iFlows

Deploy in this order (dependencies matter!):

### 7.1: Deploy Helper iFlows

```bash
# Deploy helper iFlows first (no dependencies)
1. Config_Get_Standard_Partners
2. Config_Get_Premium_Partners
```

**For each:**
1. Open iFlow
2. Click **Deploy** (top right)
3. Wait for "Started" status (60 seconds)

### 7.2: Deploy Admin iFlow

```bash
3. Admin_Upload_Partner_Registry
```

### 7.3: Deploy Main iFlow

```bash
4. Inbound_EDIFACT_ORDERS_Parser
```

**Wait 2 minutes** for all iFlows to fully start.

---

## Step 8: Get Endpoint URLs

### 8.1: Find Your Tenant Base URL

Your endpoints will look like:
```
https://[tenant-id]trial.it-cpitrial[XX]-rt.cfapps.[region].hana.ondemand.com
```

Example:
```
https://9b4b67c1trial.it-cpitrial06-rt.cfapps.eu10-001.hana.ondemand.com
```

### 8.2: Note All Endpoints

1. **Main Flow:**
   ```
   POST https://[base-url]/http/b2b/inbound/edifact/orders
   ```

2. **Admin Flow:**
   ```
   POST https://[base-url]/http/b2b/admin/upload-partners?partnerType=[standard|premium]
   ```

3. **Config Services:**
   ```
   GET https://[base-url]/http/b2b/config/partners/standard
   GET https://[base-url]/http/b2b/config/partners/premium
   ```

---

## Step 9: Upload Partner Data

### 9.1: Upload Standard Partners

```bash
curl -X POST "https://YOUR-TENANT/http/b2b/admin/upload-partners?partnerType=standard" \
  -H "Content-Type: text/plain" \
  -u YOUR_USER:YOUR_PASSWORD \
  --data-binary @config/standard_partners.csv
```

**Expected Response:**
```json
{
  "status": "SUCCESS",
  "message": "Partner registry uploaded successfully",
  "partnerType": "standard",
  "entryId": "standard_partners",
  "uploadTimestamp": "2026-04-22T...",
  "dataStore": "Partner_Registry"
}
```

### 9.2: Upload Premium Partners

```bash
curl -X POST "https://YOUR-TENANT/http/b2b/admin/upload-partners?partnerType=premium" \
  -H "Content-Type: text/plain" \
  -u YOUR_USER:YOUR_PASSWORD \
  --data-binary @config/premium_partners.csv
```

### 9.3: Verify Data Store Entries

1. **Monitor → Manage Stores → Data Stores**
2. **Click:** Partner_Registry
3. **Verify:** 2 entries visible
   - `standard_partners`
   - `premium_partners`
4. **Click each entry** to view CSV content

---

## Step 10: Verify Setup

### 10.1: Test Helper iFlows

```bash
# Test standard config service
curl -X GET "https://YOUR-TENANT/http/b2b/config/partners/standard" \
  -u YOUR_USER:YOUR_PASSWORD

# Expected: CSV text with partner data
```

### 10.2: Test Main Flow (Quick Test)

```bash
# Test with standard partner
curl -X POST "https://YOUR-TENANT/http/b2b/inbound/edifact/orders" \
  -H "Content-Type: text/plain" \
  -u YOUR_USER:YOUR_PASSWORD \
  --data-binary @test-data/standard-partner-test.edi
```

**Expected Response:**
```json
{
  "status": "SUCCESS",
  "partner": "Legacy Partner One",
  "tier": "standard",
  "sla": "24 hours"
}
```

---

## Step 11: Configure Postman (Optional)

### 11.1: Import Postman Collection

Create a new collection with these requests:

**Environment Variables:**
- `base_url`: `https://YOUR-TENANT/http`
- `username`: Your SAP CPI username
- `password`: Your SAP CPI password

**Requests:**

1. **Upload Standard Partners**
   - Method: POST
   - URL: `{{base_url}}/b2b/admin/upload-partners?partnerType=standard`
   - Auth: Basic ({{username}}, {{password}})
   - Body: Raw → Text → Paste CSV

2. **Upload Premium Partners**
   - Same as above, `partnerType=premium`

3. **Test Standard Partner**
   - Method: POST
   - URL: `{{base_url}}/b2b/inbound/edifact/orders`
   - Auth: Basic
   - Body: Raw → Text → Paste EDIFACT

4. **Test Premium Partner**
   - Same as #3, different EDIFACT (PREMIUM001 GLN)

5. **Test Unknown Partner**
   - Same as #3, unknown GLN (UNKNOWN999)

---

## Troubleshooting

### Issue: "Unauthorized" Error

**Cause:** Credentials incorrect or not configured

**Fix:**
1. Verify username/password in cURL/Postman
2. Check Security Material deployed (`tomas_credentials`)
3. Ensure HTTP adapter references correct credential name

---

### Issue: "Partner registry data not loaded"

**Cause:** Helper iFlows not responding or Data Store empty

**Fix:**
1. Check helper iFlows are deployed and "Started"
2. Verify Data Store has entries (Monitor → Data Stores)
3. Test helper endpoints directly (GET /config/partners/standard)
4. Check Message Log for HTTP call errors

---

### Issue: "Router expression error"

**Cause:** Router condition uses wrong expression type

**Fix:**
1. Open main iFlow
2. Click each route (Standard, Premium)
3. Verify Expression Type: **Simple** (not XML)
4. Condition: `${property.partnerTier} = 'standard'`

---

### Issue: iFlow fails to deploy

**Cause:** Resource conflicts or missing dependencies

**Fix:**
1. Undeploy all iFlows
2. Redeploy in order: Helpers → Admin → Main
3. Wait 60 seconds between each deployment
4. Check Deployment Status for error details

---

## Next Steps

Once setup is complete:

1. **Run comprehensive tests** - See [Testing Guide](testing-guide.md)
2. **Review message logs** - Monitor → Monitor Messages
3. **Customize partner data** - Edit CSVs in `/config/` and re-upload
4. **Add more partners** - Use admin API to dynamically update

---

## Support

For issues or questions:
- Review [ARCHITECTURE.md](../ARCHITECTURE.md) for design details
- Check SAP CPI logs: Monitor → Monitor Messages
- Open an issue on GitHub

---

## Security Checklist

Before production deployment:

- [ ] Change default credentials in Security Material
- [ ] Enable HTTPS only (disable HTTP if exposed)
- [ ] Review SAP BTP role assignments
- [ ] Enable audit logging
- [ ] Set up monitoring alerts
- [ ] Document DR/backup procedures
- [ ] Review Data Store retention policies
- [ ] Enable encryption for sensitive data stores
- [ ] Implement rate limiting on admin endpoint
- [ ] Configure IP whitelisting if needed
