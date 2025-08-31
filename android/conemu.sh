#!/bin/bash

# Function to display emulator options
function select_emulator {
    echo "Please select an emulator to start:"
    select emulator_name in $available_emulators "Cancel"; do
        if [ "$emulator_name" == "Cancel" ]; then
            echo "Operation cancelled."
            exit 0
        elif [ -n "$emulator_name" ]; then
            echo "You selected: $emulator_name"
            return
        else
            echo "Invalid selection. Please try again."
        fi
    done
}

# Get the name of the emulator to start from the input argument
emulator_name=$1

# Retrieve the list of available emulators
available_emulators=$(emulator -list-avds)

# Check if any emulators are available
if [ -z "$available_emulators" ]; then
    echo "Error: No emulators are available."
    exit 1
fi


# Check if an argument is provided
if [ -z "$emulator_name" ]; then
    echo "No emulator name provided."
    select_emulator
else
    emulator_name=$1
fi


# Check if the specified emulator exists in the list
if echo "$available_emulators" | grep -qw "$emulator_name"; then
    echo -e "\nStarting ADB emulator: $emulator_name ...\n"
    emulator -avd "$emulator_name"
else
    echo "Error: Emulator '$emulator_name' does not exist."
    echo "Available emulators:"
    echo "$available_emulators"
    exit 1
fi