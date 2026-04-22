# System Architecture

## High-Level Design

This document provides detailed technical architecture of the SAP B2B Integration Gateway.

## Component Overview

### 1. Inbound_EDIFACT_ORDERS_Parser (Main Processing iFlow)

**Purpose:** Core message processing pipeline with partner lookup and tier-based routing

**HTTP Endpoint:**
```
POST https://{tenant}/http/b2b/inbound/edifact/orders
Content-Type: text/plain
Auth: Basic
```

**Flow Steps:**

1. **HTTP Sender** - Receives EDIFACT message via HTTP POST
2. **Parse_EDIFACT_Envelope (Groovy)** - Extracts:
   - Partner GLN from UNB segment (sender qualifier)
   - Document number from BGM segment
   - Message type from UNH segment
3. **Backup_Original_Message (Content Modifier)** - Saves EDIFACT to `originalEDIFACT` property
4. **Request Reply → Config_Get_Standard_Partners** - HTTP GET to fetch standard partner CSV
5. **Save_Standard_Partners_CSV (Content Modifier)** - Stores CSV in `standardPartnersCSV` property, restores original body
6. **Request Reply → Config_Get_Premium_Partners** - HTTP GET to fetch premium partner CSV
7. **Save_Premium_Partners_CSV (Content Modifier)** - Stores CSV in `premiumPartnersCSV` property, restores original body
8. **Partner_Registry_Lookup (Groovy)** - Searches CSVs for partner GLN, sets:
   - `partnerTier`: standard | premium | unknown
   - `companyName`: Partner company name
   - `contactEmail`: Partner email
   - `slaHours`: 24 (standard) or 2 (premium)
   - `country`: Partner country code
9. **Construct_Message (Content Modifier)** - Builds metadata headers for message log
10. **Router (Content-Based)** - Routes by `${property.partnerTier}`:
    - **Route 1 (Standard):** `${property.partnerTier} = 'standard'`
      - Standard_Tier_Metadata → B2B_Standard_Messages (30d) → Standard_Response
    - **Route 2 (Premium):** `${property.partnerTier} = 'premium'`
      - Premium_Tier_Metadata → B2B_Premium_Messages (90d) → Premium_Response
    - **Route 3 (Unknown):** Otherwise
      - Pending_Partners (90d) → Unknown_Partner_Response
11. **Response Construction** - Returns JSON with processing details

**Key Properties:**

| Property | Type | Description |
|----------|------|-------------|
| partnerID | String | Trading partner GLN extracted from UNB |
| documentNumber | String | Document identifier from BGM segment |
| messageType | String | EDIFACT message type (e.g., ORDERS) |
| partnerTier | String | standard \| premium \| unknown |
| companyName | String | Partner company name from registry |
| contactEmail | String | Partner contact email |
| slaHours | String | Service level agreement (24 or 2) |
| country | String | Partner country code |
| originalEDIFACT | String | Backup of original EDIFACT message |
| standardPartnersCSV | String | Standard partner registry CSV |
| premiumPartnersCSV | String | Premium partner registry CSV |

---

### 2. Admin_Upload_Partner_Registry (Admin iFlow)

**Purpose:** Self-service partner management interface

**HTTP Endpoint:**
```
POST https://{tenant}/http/b2b/admin/upload-partners?partnerType=[standard|premium]
Content-Type: text/plain
Auth: Basic
Body: CSV content
```

**Flow Steps:**

1. **HTTP Sender** - Accepts POST with CSV body and query parameter
2. **Extract_Query_Params (Groovy)** - Parses `CamelHttpQuery` header to extract `partnerType`
   - Sets property `partnerType` (standard or premium)
   - Sets property `entryId` as `{partnerType}_partners`
   - Sets property `uploadTimestamp`
3. **Data Store Write** - Saves CSV to Global Data Store
   - Data Store: `Partner_Registry` (Global)
   - Entry ID: `${property.entryId}` (e.g., "standard_partners")
   - Retention: 365 days
4. **Success_Response (Content Modifier)** - Returns JSON confirmation

**CSV Format:**

Standard Partners:
```csv
GLN,CompanyName,ContactEmail,Country,Status
5412345000013,Acme Distribution,orders@acme.com,DE,ACTIVE
SENDER001,Legacy Partner One,legacy1@test.com,PT,ACTIVE
```

Premium Partners:
```csv
GLN,CompanyName,ContactEmail,Country,SLA_Hours,Status
5412345000044,Premium Corp,integration@premium.com,BE,2,ACTIVE
PREMIUM001,Premium Partner One,premium1@test.com,PT,2,ACTIVE
```

---

### 3. Config_Get_Standard_Partners (Helper iFlow)

**Purpose:** Expose standard partner registry as HTTP service

**HTTP Endpoint:**
```
GET https://{tenant}/http/b2b/config/partners/standard
Auth: None (internal use)
```

**Flow Steps:**

1. **HTTP Sender (GET)** - Accepts HTTP GET request
2. **Data Store Get** - Reads entry from Global Data Store
   - Data Store: `Partner_Registry` (Global)
   - Entry ID: `standard_partners`
3. **Returns** - Raw CSV text as HTTP response

---

### 4. Config_Get_Premium_Partners (Helper iFlow)

**Purpose:** Expose premium partner registry as HTTP service

**HTTP Endpoint:**
```
GET https://{tenant}/http/b2b/config/partners/premium
Auth: None (internal use)
```

**Flow Steps:**

1. **HTTP Sender (GET)** - Accepts HTTP GET request
2. **Data Store Get** - Reads entry from Global Data Store
   - Data Store: `Partner_Registry` (Global)
   - Entry ID: `premium_partners`
3. **Returns** - Raw CSV text as HTTP response

---

## Data Stores

| Name | Visibility | Retention | Purpose | Entry IDs |
|------|-----------|-----------|---------|-----------|
| Partner_Registry | Global | 365 days | Partner configuration | standard_partners, premium_partners |
| B2B_Standard_Messages | Local | 30 days | Standard tier message archive | {messageId} |
| B2B_Premium_Messages | Local | 90 days | Premium tier message archive | {messageId} |
| Pending_Partners | Local | 90 days | Unknown partner messages for review | {messageId} |

**Visibility:**
- **Global:** Accessible across all iFlows in the tenant
- **Local:** Accessible only within the owning iFlow

---

## Design Decisions

### Why Helper iFlows Instead of Direct Data Store API?

**Problem:** SAP CPI Trial doesn't support Data Store Groovy API (`ITApiFactory.getApi(DataStoreService.class)`)

**Solution:** Helper iFlows use Data Store Get component (UI-based, works in Trial) and expose data via HTTP

**Benefits:**
- ✅ Works in both Trial and Enterprise tenants
- ✅ Demonstrates microservices architecture
- ✅ Provides reusable configuration endpoints
- ✅ Clear separation of concerns (config vs processing)

**Production Alternative:**
In Enterprise tenants, you could replace HTTP calls with direct Data Store API access in Groovy for lower latency.

---

### Why Global vs Local Data Stores?

**Global (Partner_Registry):**
- Shared configuration accessible across multiple iFlows
- Enables config helper iFlows to read data
- Single source of truth for partner data

**Local (Message Stores):**
- Isolated storage per iFlow for security
- Prevents cross-iFlow data access
- Better performance (no global index)

---

### Why Content-Based Router Instead of Separate iFlows per Tier?

**Decision:** Single iFlow with router vs. 3 separate iFlows

**Reasoning:**
- Business logic is identical across tiers (only configuration differs)
- Single codebase reduces maintenance overhead
- Demonstrates proper use of content-based routing pattern
- Easy to add new tiers (just add route condition)

**When to Use Separate iFlows:**
- If tiers required fundamentally different processing logic
- If different security/compliance requirements per tier
- If independent scaling/deployment needed per tier

---

## Data Flow Diagram

```
┌─────────────┐
│ Trading     │
│ Partner     │
└──────┬──────┘
       │ POST EDIFACT
       ↓
┌──────────────────────────────────────────┐
│ Main iFlow: Inbound_EDIFACT_ORDERS_Parser│
├──────────────────────────────────────────┤
│ 1. Parse EDIFACT → Extract GLN           │
│ 2. Backup original message               │
│    ↓                                      │
│ 3. HTTP GET → Config_Get_Standard ─────┐ │
│    ↓                                    │ │
│ 4. Save CSV to property                 │ │
│    ↓                                    │ │
│ 5. HTTP GET → Config_Get_Premium ─────┐│ │
│    ↓                                   ││ │
│ 6. Save CSV to property                ││ │
│    ↓                                   ││ │
│ 7. Groovy: Search partner in CSVs     ││ │
│    ↓                                   ││ │
│ 8. Router: Route by tier               ││ │
│    ├─ Standard → B2B_Standard (30d)    ││ │
│    ├─ Premium  → B2B_Premium (90d)     ││ │
│    └─ Unknown  → Pending (90d)         ││ │
│    ↓                                   ││ │
│ 9. Return JSON response                ││ │
└────────────────────────────────────────┼┼─┘
                                         ││
┌────────────────────────────────────────┼┼─┐
│ Config_Get_Standard_Partners           ││ │
├────────────────────────────────────────┼┼─┤
│ Data Store Get: standard_partners ←────┘│ │
│ Return CSV                              │ │
└─────────────────────────────────────────┼─┘
                                          │
┌─────────────────────────────────────────┼─┐
│ Config_Get_Premium_Partners             │ │
├─────────────────────────────────────────┼─┤
│ Data Store Get: premium_partners ←──────┘ │
│ Return CSV                                │
└───────────────────────────────────────────┘
           ↑
           │ Store CSV
           │
┌──────────┴────────────────────────────────┐
│ Admin_Upload_Partner_Registry             │
├───────────────────────────────────────────┤
│ POST CSV → Parse query param              │
│ → Data Store Write (Global)               │
└───────────────────────────────────────────┘
           ↑
           │
    ┌──────┴──────┐
    │ Admin User  │
    └─────────────┘
```

---

## Sequence Diagram

```
User          Main_iFlow      Helper_Standard    Helper_Premium    DataStore
 │                │                  │                  │              │
 ├─POST EDIFACT──→│                  │                  │              │
 │                ├─Parse GLN────────┤                  │              │
 │                │                  │                  │              │
 │                ├─GET /standard───→│                  │              │
 │                │                  ├─Read std────────→│              │
 │                │                  │←─────CSV─────────┤              │
 │                │←─────CSV─────────┤                  │              │
 │                │                  │                  │              │
 │                ├─GET /premium────────────────────────→│              │
 │                │                  │                  ├─Read prem───→│
 │                │                  │                  │←────CSV──────┤
 │                │←─────────────────────────CSV────────┤              │
 │                │                  │                  │              │
 │                ├─Lookup partner───┤                  │              │
 │                │  (tier=premium)  │                  │              │
 │                │                  │                  │              │
 │                ├─Router: Premium──┤                  │              │
 │                ├─Store msg───────────────────────────────────────→  │
 │                │                  │                  │              │
 │←───200 OK──────┤                  │                  │              │
 │  {tier:premium,│                  │                  │              │
 │   sla:2h}      │                  │                  │              │
```

---

## Scalability Considerations

### Current Design (Trial/Small Scale)

**Capacity:**
- Partners: 10-100
- Messages: <1,000/day
- Latency: <2 seconds end-to-end

**Bottlenecks:**
- Sequential HTTP calls to helper iFlows
- In-memory CSV parsing (linear search)
- No caching between requests

---

### Production Enhancements

**For 100-1,000 Partners:**
1. **Cache Partner Data**
   - Store CSVs in properties once per message processing
   - Reuse for subsequent messages in same session
   
2. **Parallel HTTP Calls**
   - Fetch standard and premium CSVs concurrently
   - Use async request-reply pattern

**For 1,000+ Partners:**
1. **External Cache**
   - Redis/Memcached for partner lookup
   - Sub-millisecond response times
   
2. **Database Backend**
   - SAP HANA for structured partner data
   - SQL queries instead of CSV parsing
   
3. **Indexed Search**
   - Hash map instead of linear search
   - O(1) lookup complexity

**For 10,000+ Messages/Day:**
1. **Horizontal Scaling**
   - Deploy multiple iFlow instances
   - Load balancing via SAP BTP
   
2. **Async Processing**
   - Queue-based architecture
   - Decouple ingestion from processing

---

## Security Model

### Authentication Flow

```
External System
    ↓ Basic Auth (TLS 1.2+)
SAP CPI HTTP Endpoint
    ↓ Validate credentials
Main iFlow Processing
    ↓ Retrieve credential: "tomas_credentials"
SAP Security Material (Encrypted)
    ↓ username + password
Main iFlow → Helper iFlow
    ↓ Basic Auth (internal)
Helper iFlow
    ↓ No auth (same tenant)
Data Store Access
```

### Threat Mitigation

| Threat | Mitigation |
|--------|-----------|
| Man-in-the-middle | TLS 1.2+ encryption |
| Credential theft | Encrypted at rest in Security Material |
| Unauthorized access | SAP BTP role-based access control |
| Data tampering | Integrity checks, audit logs |
| CSRF attacks | Disabled for API-only endpoints |
| SQL injection | N/A (no SQL, uses Data Store API) |
| XSS attacks | JSON responses, no HTML rendering |

---

## Error Handling Strategy

### Error Categories

**1. Integration Errors**
- HTTP timeout calling helper iFlows
- Data Store unavailable
- Invalid EDIFACT format

**Action:** Log error, throw exception, return HTTP 500

**2. Business Errors**
- Unknown partner GLN
- Missing required EDIFACT segments

**Action:** Log, route to Pending_Partners, return HTTP 202

**3. Configuration Errors**
- Partner registry empty
- Malformed CSV data

**Action:** Log, use embedded fallback (optional), alert admin

### Retry Strategy

**Current Implementation:** None (fail fast)

**Production Enhancement:**
```
- HTTP calls: 3 retries with exponential backoff (1s, 2s, 4s)
- Data Store: 2 retries immediate
- Circuit breaker: After 5 consecutive failures, bypass helper iFlows for 60s
```

---

## Monitoring & Observability

### Key Metrics

| Metric | Target | Alert Threshold |
|--------|--------|-----------------|
| End-to-end latency | <2s | >5s |
| Partner lookup time | <50ms | >200ms |
| HTTP call failures | 0% | >1% |
| Unknown partners | <10% | >25% |
| Data Store writes | <500ms | >2s |

### Message Log Attachments

Every message includes:
1. `01_Raw_EDIFACT` - Original inbound message
2. `02_Parsed_Properties` - Extracted properties
3. `03_Partner_Lookup_Input` - GLN being searched
4. `DEBUG_Data_Source` - Source of partner data (Data Store vs Embedded)
5. `04_Partner_Lookup_Result` - Partner details and tier
6. `05_Final_Metadata` - Routing decision and SLA

---

## Deployment Architecture

```
┌─────────────────────────────────────────────────────┐
│ SAP BTP Cloud Foundry                               │
│                                                      │
│  ┌────────────────────────────────────────────────┐ │
│  │ SAP Cloud Integration (CPI) Tenant             │ │
│  │                                                 │ │
│  │  ┌──────────────────────────────────────────┐  │ │
│  │  │ Integration Flows (4 deployed)           │  │ │
│  │  │  - Inbound_EDIFACT_ORDERS_Parser         │  │ │
│  │  │  - Admin_Upload_Partner_Registry         │  │ │
│  │  │  - Config_Get_Standard_Partners          │  │ │
│  │  │  - Config_Get_Premium_Partners           │  │ │
│  │  └──────────────────────────────────────────┘  │ │
│  │                                                 │ │
│  │  ┌──────────────────────────────────────────┐  │ │
│  │  │ Data Stores                               │  │ │
│  │  │  - Partner_Registry (Global)             │  │ │
│  │  │  - B2B_Standard_Messages (Local)         │  │ │
│  │  │  - B2B_Premium_Messages (Local)          │  │ │
│  │  │  - Pending_Partners (Local)              │  │ │
│  │  └──────────────────────────────────────────┘  │ │
│  │                                                 │ │
│  │  ┌──────────────────────────────────────────┐  │ │
│  │  │ Security Material                         │  │ │
│  │  │  - tomas_credentials (User Credentials)  │  │ │
│  │  └──────────────────────────────────────────┘  │ │
│  └─────────────────────────────────────────────────┘ │
│                                                      │
└─────────────────────────────────────────────────────┘
```

---

## Technology Stack

| Layer | Technology | Version |
|-------|-----------|---------|
| Platform | SAP Business Technology Platform | Cloud |
| Integration | SAP Cloud Integration (CPI) | Latest |
| Runtime | Apache Camel | 3.x (embedded) |
| Scripting | Groovy | 2.5 |
| Protocols | HTTP/REST, HTTPS | 1.1, TLS 1.2+ |
| Message Format | UN/EDIFACT | D.96A |
| Storage | SAP CPI Data Store | N/A |
| Authentication | Basic Auth | RFC 7617 |

---

## Future Enhancements

1. **Advanced Partner Matching**
   - Support for GLN ranges (e.g., 5412345000000-5412345999999)
   - Regex patterns for partner identification
   - Multi-field matching (GLN + sender qualifier)

2. **SLA Monitoring**
   - Real-time SLA tracking
   - Automated escalation for SLA breaches
   - Dashboard with partner performance metrics

3. **Message Transformation**
   - EDIFACT to JSON conversion
   - Support for multiple EDIFACT versions
   - Custom mapping rules per partner

4. **Advanced Routing**
   - Geographic routing (route by partner country)
   - Time-based routing (peak vs off-peak)
   - Load balancing across multiple backends

5. **Partner Portal**
   - Web UI for partner self-registration
   - Real-time message tracking
   - SLA performance dashboards
