#pragma once
#include <stdint.h>

/// A non-exclusive control endpoint for exactly one Dell 413C:C03D camera.
typedef struct DellCamera DellCamera;
DellCamera *DellCameraConnect(uint64_t *session, uint64_t *linkSpeed);
void DellCameraRelease(DellCamera *camera);
int32_t DellCameraRequest(DellCamera *camera, uint16_t address, uint8_t request,
                          uint8_t width, uint16_t *value);

/// Registry-only lookup. Zero denotes no unique camera.
uint64_t DellCameraSession(void);
