# Push the final SP25 Pulse project to GitHub

The repository already contains the Xcode project. The latest Swift changes on your Mac must be included in the final commit as well as the analysis and report files in this release package.

## 1. Copy the release package

1. Download `SP25Pulse_GitHub_Release_Package.zip`.
2. Extract its contents into the root of your existing project folder: `~/Developer/SP25_Project`.
3. Merge the folders when macOS asks. Do not replace the existing `SP25Pulse` Xcode project folder.

The package adds `analysis/`, `results/`, and `docs/`, and updates the root `README.md`.

## 2. Check the local files

Open Terminal and run:

```bash
cd "$HOME/Developer/SP25_Project"
git status --short
```

Make sure the latest Xcode source files are present under `SP25Pulse/SP25Pulse/`, especially:

- `CameraManager.swift`
- `ContentView.swift`
- `PulseEstimator.swift`
- `PPGCSVDocument.swift`

`PulseEstimator.swift` must be included in the app folder before the final push.

## 3. Check that raw recordings are ignored

The repository `.gitignore` already excludes `experiments/raw_data/`. Confirm it with:

```bash
git check-ignore -v experiments/raw_data/SP25Pulse_Live_Test_01.csv
```

It should print the `.gitignore` rule. Do not commit raw camera recordings.

## 4. Stage, commit and push

```bash
git add SP25Pulse/
git add README.md analysis/ results/ docs/
git status --short
git diff --cached --stat
git commit -m "Finalize SP25 Pulse app and signal analysis"
git push origin main
git status -sb
```

Before committing, check `git status --short`: it should show the Swift source changes and the new analysis, report, screenshots and graphs. It should not show any CSV files from `experiments/raw_data/`.

After pushing, open the GitHub repository and confirm that `PulseEstimator.swift`, `analysis/`, `results/` and `docs/Final_Report.pdf` are visible.

## 5. Give the instructor access

The repository is currently private. Before putting the link in the submission portal, either add the instructor as a collaborator or change the repository visibility to Public after checking that no personal data or credentials are present. Raw recordings are excluded from the release package and `.gitignore`.

## 6. How another iOS developer can run the app

They can clone the repository, open `SP25Pulse/SP25Pulse.xcodeproj` in Xcode, select the app target, set their own Apple development team under Signing & Capabilities, connect an iPhone, and press Run. A physical iPhone is required for camera and flashlight PPG acquisition.
