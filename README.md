# Enterprise HxH Production Control Analytics

A collection of advanced, highly optimized SQL Server Stored Procedures designed to aggregate high-throughput, real-time manufacturing execution system (MES) data into actionable business intelligence matrices.

## 📋 Business Context & Purpose
In high-volume manufacturing environments, legacy dashboards often struggle to query millions of rows of real-time history data without locking tables or timing out. 

This repository demonstrates a custom **Data Materialization and Dynamic Pivot Architecture** that structures raw assembly line data into a clean, web-ready hour-by-hour (HxH) production matrix. It explicitly handles complex factory constraints, such as:
* Non-standard shift times (e.g., shifts rolling over midnight, 06:00 AM – 05:59 AM).
* Asynchronous station routing and "First-Pass" yield logic to prevent double-counting.
* Real-time calculation of production targets (Goals vs. Actuals) with automated threshold coloring (Green, Yellow, White) for UI rendering.

---

## 🛠️ System Architecture & Data Flow

The solution utilizes a decoupled, modular approach to minimize database engine load. Instead of monolithic queries, the system stages facts into temporary materialized views before performing heavy transformations.

### 1. The Core Aggregator (`udp_HxH_Dashboard_Output.sql`)
The base foundational procedure that scrubs the raw operational history (`ffHistory`).
* **Features:** * Safely parses dynamic CSV parameters for Part Numbers and Station IDs without relying on risky scalar functions.
  * Implements `ROW_NUMBER() OVER (PARTITION BY...)` window functions to isolate absolute "First-Pass" occurrences.
  * Filters out systemic testing artifacts, placeholder serials (`LOT%`, `&&PH%`), and failed units.

### 2. State Materialization (`udp_HxH_Dashboard_Table_Detail_Read.sql`)
Acts as the orchestration layer. It pulls the scrubbed data from the aggregator and caches it into a highly indexed Global Temporary Table (`##HxH_Dashboard_Detail`). This ensures that downstream web requests do not have to recalculate the heavy base logic multiple times per session.

### 3. Dynamic Matrix Engine (`udp_HxH_Dashboard_Table_Read.sql`)
The visualization engine. It constructs a complex, dynamic `PIVOT` query at runtime based on the specific manufacturing area requested.
* **Features:**
  * Uses XML pathing (`FOR XML PATH`) to dynamically generate column headers based on active factory stations.
  * Injects UI-layer presentation logic directly into the dataset (e.g., calculating percentage deltas and assigning Red/Yellow/Green status strings).
  * Synthesizes future-hour padding to ensure dashboard tables render fully 24-hour shift grids, even mid-day.

### 4. KPI Summarization (`udp_HxH_Dashboard_KPI_Read.sql`)
A lightweight, lightning-fast readout procedure that queries the materialized temporary table to extract total shift metrics, daily goals, and delta variances.

---

## 💻 Technical Highlights
* **Dynamic SQL Execution:** Secure utilization of `sp_executesql` to build un-plannable pivot matrices on the fly.
* **Window Functions:** Heavy utilization of partitioning and ranking to manage complex data lineage.
* **Legacy Refactoring:** Modernized legacy IIS logic directly into the database tier for massive performance gains.
