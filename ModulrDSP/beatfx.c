/**
 * beatfx
 * Connects the generated Faust effects to the audio render loop.
 */

#include "ModulrDSP.h"

#include <pthread.h>
#include <string.h>

typedef struct {
    void *metaInterface;
    void (*declare)(void *, const char *, const char *);
} MetaGlue;

typedef struct {
    void *uiInterface;
    void (*openVerticalBox)(void *, const char *);
    void (*closeBox)(void *);
    void (*addHorizontalSlider)(void *, const char *, float *, float, float, float, float);
    void (*addNumEntry)(void *, const char *, float *, float, float, float, float);
} UIGlue;

#include "generated/beatfx.h"

struct ModulrBeatFX {
    BeatFX *dsp;
    float *effect;
    float *period;
};

static const float shortestPeriod = 0.05f;
static pthread_once_t tables = PTHREAD_ONCE_INIT;

static void fillTables(void) { classInitBeatFX(0); }

static void openBox(void *ui, const char *label) {}
static void closeBox(void *ui) {}

static void addControl(void *ui, const char *label, float *zone, float initial, float low, float high, float step) {
    ModulrBeatFX *fx = ui;
    if (strcmp(label, "effect") == 0) fx->effect = zone;
    if (strcmp(label, "period") == 0) fx->period = zone;
}

ModulrBeatFX *modulr_beatfx_create(int sampleRate) {
    ModulrBeatFX *fx = calloc(1, sizeof(ModulrBeatFX));
    if (!fx) return NULL;
    fx->dsp = newBeatFX();
    if (!fx->dsp) {
        free(fx);
        return NULL;
    }
    pthread_once(&tables, fillTables);
    instanceInitBeatFX(fx->dsp, sampleRate);
    UIGlue glue = { fx, openBox, closeBox, addControl, addControl };
    buildUserInterfaceBeatFX(fx->dsp, &glue);
    return fx;
}

void modulr_beatfx_destroy(ModulrBeatFX *fx) {
    if (!fx) return;
    deleteBeatFX(fx->dsp);
    free(fx);
}

void modulr_beatfx_reset(ModulrBeatFX *fx) {
    instanceClearBeatFX(fx->dsp);
}

void modulr_beatfx_process(ModulrBeatFX *fx, int effect, float period, int frames,
                           const float *inLeft, const float *inRight, float *outLeft, float *outRight) {
    if (fx->effect) *fx->effect = (float)effect;
    if (fx->period) *fx->period = fmaxf(shortestPeriod, period);
    float *inputs[2] = { (float *)inLeft, (float *)inRight };
    float *outputs[2] = { outLeft, outRight };
    computeBeatFX(fx->dsp, frames, inputs, outputs);
}
