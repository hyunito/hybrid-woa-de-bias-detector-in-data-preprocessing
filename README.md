# Demographic Bias Auditing Using Whale Optimization Algorithm, Differential Evolution, and Hybrid WOA-DE Algorithms

This repository implements a data preprocessing pipeline combined with an auditing tool designed to detect demographic bias propagation across data transformations. It uses a **Whale Optimization Algorithm (WOA)**, **Differential Evolution (DE)**, and **Hybrid WOA-DE** algorithms to scan intersectional demographic combinations and identify hidden bias hotspots within data pipeline steps.

---

## Prerequisites

Before running the project, verify that the following dependencies are installed on your machine:
* **[Python 3.10+](https://www.python.org/downloads/)**
* **[Node.js (v18 or higher)](https://nodejs.org/)** and **npm**
* **PostgreSQL** (optional)

---


## Setup and Installation Guide

### 1. Backend Setup

From the repository root, install the required Python packages:

```bash
python -m pip install -r requirements.txt
```


### 2. Frontend Setup

From the repository root, navigate into the frontend directory and install dependencies:

```bash
cd frontend
npm install
```

Once started, open your browser and navigate to:
**[http://localhost:5173](http://localhost:5173)**

## Portable Windows Build

The portable build requires 64-bit Python 3.13.13, Node.js, and npm on the build machine. From the repository root, run:

```powershell
.\build_portable.ps1
```

Before building, place the Windows icon at `frontend\public\icons\proba-icon.ico`. If it is found at the old generated path `frontend\dist\icons\proba-icon.ico`, the script first saves a durable copy under `frontend\public\icons` before Vite rebuilds `dist`. The script uses the ICO as the `PROBA.exe` icon, builds the frontend, downloads the matching embeddable Python runtime, installs the packages from `requirements.txt`, and creates `portable-build\PROBA-Portable`. Launch `PROBA.exe` (or `Start PROBA.bat`) to open the app in your browser. The backend shuts down when its app tabs close; if the browser cannot send a close notice, it shuts down after about 90 seconds without a heartbeat. If the output folder already exists, preserve any data you need and move or remove that specific folder before rebuilding. The build excludes local backend settings, audit history, and provenance data; the app creates fresh storage when launched. Node.js is needed only on the build machine, not to run the portable app.


