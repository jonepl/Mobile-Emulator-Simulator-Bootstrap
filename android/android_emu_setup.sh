#!/bin/bash
set -e

# Define install location
ANDROID_HOME="$HOME/Library/Android/sdk"
CMDLINE_TOOLS="$ANDROID_HOME/cmdline-tools/latest"

# Ensure Homebrew is installed
if ! command -v brew &>/dev/null; then
  echo "Homebrew not found. Installing..."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
fi

# Check if Java is installed and compatible (11 or 17) (required for sdkmanager/avdmanager)
if command -v java &>/dev/null; then
  JAVA_VERSION=$(java -version 2>&1 | awk -F[\".] '/version/ {print $2}')
  if [[ "$JAVA_VERSION" == "11" || "$JAVA_VERSION" == "17" ]]; then
    echo "Found compatible Java version: $(java -version 2>&1 | head -n 1)"
  else
    echo "Incompatible Java version detected. Installing Temurin 17..."
    brew install --cask temurin@17
  fi
else
  echo "Java not found. Installing Temurin 17..."
  brew install --cask temurin@17
fi

# Create base directories
mkdir -p "$ANDROID_HOME/cmdline-tools"

# Download Android command line tools
if [ ! -d "$CMDLINE_TOOLS" ]; then
  echo "Downloading Android Command Line Tools..."
  mkdir -p "$CMDLINE_TOOLS"
  curl -o /tmp/commandlinetools.zip https://dl.google.com/android/repository/commandlinetools-mac-11076708_latest.zip
  unzip -q /tmp/commandlinetools.zip -d "$ANDROID_HOME/cmdline-tools"
  mv "$ANDROID_HOME/cmdline-tools/cmdline-tools" "$CMDLINE_TOOLS"
  rm /tmp/commandlinetools.zip
fi

# Add tools to PATH
export PATH="$CMDLINE_TOOLS/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"

# Accept licenses automatically
yes | sdkmanager --licenses

# Install required SDK components
sdkmanager --install \
  "platform-tools" \
  "emulator" \
  "platforms;android-34" \
  "system-images;android-34;google_apis;$(uname -m | sed 's/x86_64/x86_64/;s/arm64/arm64-v8a/')"

# Create an emulator if one does not exist
AVD_NAME="Pixel_6_API_34"
if ! avdmanager list avd | grep -q "$AVD_NAME"; then
  echo "Creating AVD: $AVD_NAME"
  avdmanager create avd -n "$AVD_NAME" -k "system-images;android-34;google_apis;$(uname -m | sed 's/x86_64/x86_64/;s/arm64/arm64-v8a/')" -d pixel_6
fi

echo "Android SDK setup complete."
echo "You can now run your emulator launcher script!"
