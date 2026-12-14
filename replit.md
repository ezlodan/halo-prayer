# Halo demo site

## Run

Start the **Start application** workflow. It serves the self-contained `index.html` on port 5000; there is no build step.

## Preview

- `/` opens the unified Mac and iPhone product page.
- `/?open` opens the Mac notch demo.
- `/?tile=niy`, `/?tile=arr`, `/?tile=tas`, `/?tile=qib`, or `/?tile=snn` opens a feature instrument.
- `/?niyyah` starts the Niyyah demo session.

The prayer-time calculator loads `adhan` from jsDelivr. The Mac download links to the GitHub release. The iPhone button currently links to the iOS source because no public TestFlight invite has been provided; replace it with the Apple invite URL after a build is uploaded to App Store Connect.
