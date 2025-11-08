# River Drought Navigation Index

## Overview

The River Drought Navigation Index is a parametric insurance system designed to provide financial protection for barge operators affected by draft restrictions due to low river stages. This smart contract solution monitors river gauge data and automatically triggers payouts when navigational conditions fall below specified thresholds.

## Problem Statement

During drought conditions, river water levels can drop significantly, forcing barge operators to reduce cargo loads or halt operations entirely. These draft restrictions lead to:
- Reduced cargo capacity
- Increased transportation costs
- Operational delays
- Revenue losses

This system provides automated, transparent financial compensation when these conditions occur.

## System Architecture

The River Drought Navigation Index consists of three core smart contracts:

### 1. Stage Oracle (`stage-oracle.clar`)
**Purpose**: Gauge network assimilation and percentile anomalies

This contract serves as the data oracle for the system, providing:
- Real-time river stage measurements from multiple gauge stations
- Historical percentile calculations to determine anomaly severity
- Data quality validation and timestamp verification
- Multi-gauge data aggregation

**Key Features**:
- Authorized data providers can submit gauge readings
- Percentile-based anomaly detection
- Historical data storage for trend analysis

### 2. Channel Depth Model (`channel-depth-model.clar`)
**Purpose**: Bathymetry-adjusted navigability estimates by reach

This contract translates raw stage data into practical navigability metrics:
- Channel depth calculations based on stage and bathymetry
- Reach-specific depth thresholds for various vessel drafts
- Navigability status determination (full, restricted, impassable)
- Real-time draft restriction calculations

**Key Features**:
- Bathymetric data management for different river reaches
- Depth-to-draft conversion algorithms
- Vessel class compatibility checking

### 3. Draft Restriction Payouts (`draft-restriction-payouts.clar`)
**Purpose**: Automated payouts when stage thresholds are breached for N consecutive days

This contract handles the insurance logic and payout execution:
- Policy creation and management
- Threshold monitoring with consecutive day tracking
- Automated payout calculations based on severity and duration
- Claims processing and settlement

**Key Features**:
- Parametric trigger conditions (stage thresholds + duration)
- Multi-tiered payout structures
- Automated claims adjudication
- Transparent payout calculation

## How It Works

1. **Data Collection**: The Stage Oracle receives authenticated river gauge readings from authorized data providers
2. **Analysis**: The Channel Depth Model processes stage data along with bathymetric information to determine actual navigability
3. **Monitoring**: The Draft Restriction Payouts contract continuously monitors conditions against policy thresholds
4. **Trigger**: When stage levels drop below thresholds for the specified consecutive days, payouts automatically trigger
5. **Settlement**: Funds are distributed to affected policyholders based on pre-defined payout formulas

## Use Cases

- **Barge Operators**: Protect against revenue loss during low-water periods
- **Shipping Companies**: Hedge against draft restriction delays
- **Supply Chain Managers**: Mitigate financial risk from river navigation disruptions
- **Agricultural Exporters**: Ensure financial stability during harvest season droughts

## Technical Details

### Built With
- **Clarity**: Smart contract language for Stacks blockchain
- **Clarinet**: Development environment and testing framework

### Key Concepts
- **Parametric Insurance**: Payouts based on objective, measurable triggers (not claims)
- **Consecutive Day Tracking**: Ensures persistent conditions before triggering payouts
- **Percentile Anomalies**: Context-aware severity assessment using historical data
- **Bathymetric Adjustment**: Accounts for variable river channel geometry

## Development

### Prerequisites
- Clarinet installed
- Node.js and npm
- Git

### Setup
```bash
# Clone the repository
git clone <repository-url>
cd River-Drought-Navigation-Index

# Check contract syntax
clarinet check

# Run tests
clarinet test
```

### Project Structure
```
River-Drought-Navigation-Index/
├── contracts/
│   ├── stage-oracle.clar
│   ├── channel-depth-model.clar
│   └── draft-restriction-payouts.clar
├── tests/
│   └── *.test.ts
├── settings/
│   ├── Devnet.toml
│   ├── Testnet.toml
│   └── Mainnet.toml
├── Clarinet.toml
└── README.md
```

## Contract Specifications

### Stage Oracle
- Stores gauge readings with timestamps
- Validates data provider authorization
- Calculates percentile rankings
- Provides read-only data access functions

### Channel Depth Model
- Maps river reaches to bathymetric profiles
- Calculates available channel depth from stage data
- Determines draft restrictions by vessel class
- Updates navigability status

### Draft Restriction Payouts
- Creates and manages insurance policies
- Tracks consecutive threshold breach days
- Calculates payout amounts based on severity tiers
- Processes automated settlements

## Security Considerations

- Data provider authorization controls
- Read-only public data access
- Protected policy management functions
- Immutable payout calculation logic
- Transparent on-chain verification

## Future Enhancements

- Multi-river support
- Dynamic premium calculation
- Historical claims analytics
- Integration with weather prediction models
- Support for additional vessel types

## License

MIT License

## Contributors

Built with Clarinet for the Stacks blockchain ecosystem.

---

*This system provides parametric insurance coverage for river navigation disruptions. Payouts are automatically triggered based on objective measurements, ensuring fast, transparent, and fair compensation.*
