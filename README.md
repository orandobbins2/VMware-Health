# VMware Health

**PowerShell 7.2+ · Virtual infrastructure analytics · Offline synthetic telemetry**

A VM can report high CPU demand without waiting for processor time. A datastore can be detached without being full. This project shows how distinguishing those conditions changes an infrastructure review.

![Synthetic infrastructure checklist](demo/Preview.png)

[Download the demo and source](https://github.com/orandobbins2/VMware-Health/archive/refs/heads/main.zip). Extract and open **demo/VMware-Health.html** in a browser. No modules, VMware environment or sign-in required. The failing checklist is intentional. It describes generated infrastructure conditions.

### Reproduce an investigation

1. In **CPU analysis**, open vm-003. Compare its daily and weekly P95 load and normalized CPU Ready. Open vm-024 to compare high load with missing Ready evidence.
2. Change a failure threshold and choose **Compare**. Changed windows appear alongside their baseline result. Close the scenario by switching tabs. PowerShell output remains unchanged.
3. Under **Storage**, compare pool-01 with pool-04. The former has capacity pressure. The latter requires availability review.
4. In **Coverage**, investigate missing counters, unavailable guest inventories, system VMs and a deliberately stale mount exclusion. **Evidence** exports the filtered table.

### Run locally

~~~powershell
./Test.ps1
./Run.ps1
./Run.ps1 -Site Summit -VMs 240 -Seed 9 -Output ./second
~~~

Run from an extracted project root. The default output is **out/**. Use **-ShowAll** to include passing rows on the console. Each build replaces its generated reports in the chosen output directory. Edit the fictional site and threshold settings in [Policy.json](Policy.json). The regression tests use the shipped baseline. Keep the demo synthetic.

### Method

- The [analysis engine](Health.ps1) builds independent 24-hour and seven-day series with 288 and 336 samples respectively. These are separate synthetic rollups, so the daily series is not a subset of the weekly series. Time is in seconds relative to the snapshot.
- P95 uses the nearest rank. CPU Ready percent is ready milliseconds divided by interval milliseconds and vCPU count, multiplied by 100. The interval comes from the middle sorted timestamp gap, falling back to the normal rollup period for a lone sample.
- A CPU failure requires both percentiles at or above their failure limits. Either warning threshold triggers review. A missing Ready series cannot establish contention. P95 peaks need not coincide. These checks support investigation, not a resizing recommendation.
- Guest disk tests require both low percentage and low absolute free space. A detached datastore gets an availability warning before applying free-space checks. The guest-to-pool link is illustrative placement, not a measured dependency.
- Failure takes priority over collection errors. Errors yield Unknown ahead of warnings. A valid result survives partial missing data, while an entirely missing or excluded check is Unknown. CPU findings count each VM once even when both windows breach thresholds. ByVM.csv keeps the highest-load window and separately reports the combined severity.
- Console warning limits do not truncate [evidence](demo/Evidence.csv). The HTML contains raw sample arrays. Other exports include VM inventory, stage checklist, worst-window summary and unmatched exclusions. All names, placement, sample values, timings and demonstration policy examples are fictional or illustrative.

This AI-assisted portfolio implementation replaces live collection with generated measurements. It does not connect to systems, import administrative tooling or contain production configuration.
