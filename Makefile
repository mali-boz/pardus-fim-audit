CC      ?= gcc
CFLAGS  := -Wall -Wextra -O2 -std=c11 -D_POSIX_C_SOURCE=200809L

SRC_DIR   := src
BUILD_DIR := build
BIN_DIR   := bin

TARGET := $(BIN_DIR)/fim-scanner
OBJS   := $(BUILD_DIR)/md5.o $(BUILD_DIR)/fim_scanner.o

.PHONY: all clean

all: $(TARGET)

$(TARGET): $(OBJS) | $(BIN_DIR)
	$(CC) $(CFLAGS) -o $@ $(OBJS)

$(BUILD_DIR)/md5.o: $(SRC_DIR)/md5.c $(SRC_DIR)/md5.h | $(BUILD_DIR)
	$(CC) $(CFLAGS) -c $< -o $@

$(BUILD_DIR)/fim_scanner.o: $(SRC_DIR)/fim_scanner.c $(SRC_DIR)/md5.h | $(BUILD_DIR)
	$(CC) $(CFLAGS) -c $< -o $@

$(BUILD_DIR) $(BIN_DIR):
	mkdir -p $@

clean:
	rm -rf $(BUILD_DIR) $(BIN_DIR)
