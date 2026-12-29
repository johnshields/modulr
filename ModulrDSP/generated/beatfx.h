/* ------------------------------------------------------------
name: "beatfx"
Code generated with Faust 2.95.5 (https://faust.grame.fr)
Compilation options: -lang c -fpga-mem-th 4 -ct 1 -cn BeatFX -es 1 -mcd 16 -mdd 1024 -mdy 33 -single -ftz 0
------------------------------------------------------------ */

#ifndef  __BeatFX_H__
#define  __BeatFX_H__

#ifndef FAUSTFLOAT
#define FAUSTFLOAT float
#endif 


#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32)
#define RESTRICT __restrict
#else
#define RESTRICT __restrict__
#endif

#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#ifndef FAUST_INT_WRAP
#define FAUST_INT_WRAP
static inline int faust_wrap_add(int a, int b) { return (int)((unsigned int)a + (unsigned int)b); }
static inline int faust_wrap_sub(int a, int b) { return (int)((unsigned int)a - (unsigned int)b); }
static inline int faust_wrap_mul(int a, int b) { return (int)((unsigned int)a * (unsigned int)b); }
#endif


typedef struct {
	int iVec3[2];
	int iRec1[2];
	int fSampleRate;
} BeatFXSIG0;

static BeatFXSIG0* newBeatFXSIG0() { return (BeatFXSIG0*)calloc(1, sizeof(BeatFXSIG0)); }
static void deleteBeatFXSIG0(BeatFXSIG0* dsp) { free(dsp); }

int getNumInputsBeatFXSIG0(BeatFXSIG0* RESTRICT dsp) {
	return 0;
}
int getNumOutputsBeatFXSIG0(BeatFXSIG0* RESTRICT dsp) {
	return 1;
}

static void instanceInitBeatFXSIG0(BeatFXSIG0* dsp, int sample_rate) {
	dsp->fSampleRate = sample_rate;
	/* C99 loop */
	{
		int l3;
		for (l3 = 0; l3 < 2; l3 = faust_wrap_add(l3, 1)) {
			dsp->iVec3[l3] = 0;
		}
	}
	/* C99 loop */
	{
		int l4;
		for (l4 = 0; l4 < 2; l4 = faust_wrap_add(l4, 1)) {
			dsp->iRec1[l4] = 0;
		}
	}
}

static void fillBeatFXSIG0(BeatFXSIG0* dsp, int count, float* table) {
	/* C99 loop */
	{
		int i1;
		for (i1 = 0; i1 < count; i1 = faust_wrap_add(i1, 1)) {
			dsp->iVec3[0] = 1;
			dsp->iRec1[0] = (faust_wrap_add(dsp->iVec3[1], dsp->iRec1[1])) % 65536;
			table[i1] = sinf(9.58738e-05f * (float)(dsp->iRec1[0]));
			dsp->iVec3[1] = dsp->iVec3[0];
			dsp->iRec1[1] = dsp->iRec1[0];
		}
	}
}

typedef struct {
	int fSampleRate;
} BeatFXSIG1;

static BeatFXSIG1* newBeatFXSIG1() { return (BeatFXSIG1*)calloc(1, sizeof(BeatFXSIG1)); }
static void deleteBeatFXSIG1(BeatFXSIG1* dsp) { free(dsp); }

int getNumInputsBeatFXSIG1(BeatFXSIG1* RESTRICT dsp) {
	return 0;
}
int getNumOutputsBeatFXSIG1(BeatFXSIG1* RESTRICT dsp) {
	return 1;
}

static void instanceInitBeatFXSIG1(BeatFXSIG1* dsp, int sample_rate) {
	dsp->fSampleRate = sample_rate;
}

static void fillBeatFXSIG1(BeatFXSIG1* dsp, int count, float* table) {
	/* C99 loop */
	{
		int i2;
		for (i2 = 0; i2 < count; i2 = faust_wrap_add(i2, 1)) {
			table[i2] = 0.0f;
		}
	}
}

typedef struct {
	int iVec9[2];
	int iRec19[2];
	int fSampleRate;
} BeatFXSIG2;

static BeatFXSIG2* newBeatFXSIG2() { return (BeatFXSIG2*)calloc(1, sizeof(BeatFXSIG2)); }
static void deleteBeatFXSIG2(BeatFXSIG2* dsp) { free(dsp); }

int getNumInputsBeatFXSIG2(BeatFXSIG2* RESTRICT dsp) {
	return 0;
}
int getNumOutputsBeatFXSIG2(BeatFXSIG2* RESTRICT dsp) {
	return 1;
}

static void instanceInitBeatFXSIG2(BeatFXSIG2* dsp, int sample_rate) {
	dsp->fSampleRate = sample_rate;
	/* C99 loop */
	{
		int l27;
		for (l27 = 0; l27 < 2; l27 = faust_wrap_add(l27, 1)) {
			dsp->iVec9[l27] = 0;
		}
	}
	/* C99 loop */
	{
		int l28;
		for (l28 = 0; l28 < 2; l28 = faust_wrap_add(l28, 1)) {
			dsp->iRec19[l28] = 0;
		}
	}
}

static void fillBeatFXSIG2(BeatFXSIG2* dsp, int count, float* table) {
	/* C99 loop */
	{
		int i3;
		for (i3 = 0; i3 < count; i3 = faust_wrap_add(i3, 1)) {
			dsp->iVec9[0] = 1;
			dsp->iRec19[0] = (faust_wrap_add(dsp->iVec9[1], dsp->iRec19[1])) % 65536;
			table[i3] = cosf(9.58738e-05f * (float)(dsp->iRec19[0]));
			dsp->iVec9[1] = dsp->iVec9[0];
			dsp->iRec19[1] = dsp->iRec19[0];
		}
	}
}

static float ftbl0BeatFXSIG0[65536];
static float ftbl2BeatFXSIG2[65536];

#ifndef FAUSTCLASS 
#define FAUSTCLASS BeatFX
#endif

#ifdef __APPLE__ 
#define exp10f __exp10f
#define exp10 __exp10
#endif
#ifndef FAUSTMAXI
#define FAUSTMAXI
static inline int faustmaxi(int a, int b) { return (a > b) ? a : b; }
static inline int faustmini(int a, int b) { return (a < b) ? a : b; }
#endif

typedef struct {
	FAUSTFLOAT fEntry0;
	float fVec0[2];
	int iVec1[2];
	int IOTA0;
	float fVec2[2048];
	int fSampleRate;
	float fConst0;
	float fConst1;
	FAUSTFLOAT fHslider0;
	int iRec3[2];
	int iRec2[2];
	float fRec0[2];
	float fVec4[2];
	float fConst2;
	float fRec5[2];
	float fVec5[2];
	float fVec6[262144];
	float fRec4[262144];
	int iVec7[2];
	float fConst3;
	float fRec6[2];
	float fConst4;
	float fRec7[2];
	float fRec8[2];
	float fConst5;
	float fRec12[2];
	float fRec11[2];
	float fRec10[2];
	float fRec9[2];
	int iRec15[2];
	float fRec13[2];
	float fRec14[2];
	int iRec16[2];
	int iRec17[2];
	float ftbl1[131072];
	float fVec8[2048];
	float fRec18[2];
	float fRec20[2];
	float fRec21[2];
	float fRec25[2];
	float fRec24[2];
	float fRec23[2];
	float fRec22[2];
	float fRec26[2];
	float fRec27[2];
	float ftbl3[131072];
} BeatFX;

BeatFX* newBeatFX() { 
	BeatFX* dsp = (BeatFX*)calloc(1, sizeof(BeatFX));
	return dsp;
}

void deleteBeatFX(BeatFX* dsp) { 
	free(dsp);
}

void metadataBeatFX(MetaGlue* m) { 
	m->declare(m->metaInterface, "basics.lib/name", "Faust Basic Element Library");
	m->declare(m->metaInterface, "basics.lib/version", "1.23.10");
	m->declare(m->metaInterface, "compile_options", "-lang c -fpga-mem-th 4 -ct 1 -cn BeatFX -es 1 -mcd 16 -mdd 1024 -mdy 33 -single -ftz 0");
	m->declare(m->metaInterface, "delays.lib/name", "Faust Delay Library");
	m->declare(m->metaInterface, "delays.lib/version", "1.3.4");
	m->declare(m->metaInterface, "filename", "beatfx.dsp");
	m->declare(m->metaInterface, "filters.lib/name", "Faust Filters Library");
	m->declare(m->metaInterface, "filters.lib/svf:author", "Oleg Nesterov");
	m->declare(m->metaInterface, "filters.lib/svf:copyright", "Copyright (C) 2020 Oleg Nesterov <oleg@redhat.com>");
	m->declare(m->metaInterface, "filters.lib/svf:license", "LicenseRef-STK-4.3");
	m->declare(m->metaInterface, "filters.lib/tf1:author", "Julius O. Smith III");
	m->declare(m->metaInterface, "filters.lib/tf1:copyright", "Copyright (C) 2003-2019 by Julius O. Smith III <jos@ccrma.stanford.edu>");
	m->declare(m->metaInterface, "filters.lib/tf1:license", "LicenseRef-STK-4.3");
	m->declare(m->metaInterface, "filters.lib/version", "1.13.7");
	m->declare(m->metaInterface, "maths.lib/author", "GRAME");
	m->declare(m->metaInterface, "maths.lib/copyright", "GRAME");
	m->declare(m->metaInterface, "maths.lib/license", "LicenseRef-LGPL-2.1-or-later-with-Faust-exception");
	m->declare(m->metaInterface, "maths.lib/name", "Faust Math Library");
	m->declare(m->metaInterface, "maths.lib/version", "2.9.6");
	m->declare(m->metaInterface, "name", "beatfx");
	m->declare(m->metaInterface, "noises.lib/name", "Faust Noise Generator Library");
	m->declare(m->metaInterface, "noises.lib/version", "1.9.3");
	m->declare(m->metaInterface, "oscillators.lib/name", "Faust Oscillator Library");
	m->declare(m->metaInterface, "oscillators.lib/version", "1.9.6");
	m->declare(m->metaInterface, "platform.lib/name", "Generic Platform Library");
	m->declare(m->metaInterface, "platform.lib/version", "1.3.2");
	m->declare(m->metaInterface, "routes.lib/name", "Faust Signal Routing Library");
	m->declare(m->metaInterface, "routes.lib/version", "1.4.1");
	m->declare(m->metaInterface, "signals.lib/name", "Faust Routing Library");
	m->declare(m->metaInterface, "signals.lib/version", "1.8.3");
}

int getSampleRateBeatFX(BeatFX* RESTRICT dsp) {
	return dsp->fSampleRate;
}

int getNumInputsBeatFX(BeatFX* RESTRICT dsp) {
	return 2;
}
int getNumOutputsBeatFX(BeatFX* RESTRICT dsp) {
	return 2;
}

void classInitBeatFX(int sample_rate) {
	BeatFXSIG0* sig0 = newBeatFXSIG0();
	instanceInitBeatFXSIG0(sig0, sample_rate);
	fillBeatFXSIG0(sig0, 65536, ftbl0BeatFXSIG0);
	BeatFXSIG2* sig2 = newBeatFXSIG2();
	instanceInitBeatFXSIG2(sig2, sample_rate);
	fillBeatFXSIG2(sig2, 65536, ftbl2BeatFXSIG2);
	deleteBeatFXSIG0(sig0);
	deleteBeatFXSIG2(sig2);
}

void instanceResetUserInterfaceBeatFX(BeatFX* dsp) {
	dsp->fEntry0 = (FAUSTFLOAT)(0.0f);
	dsp->fHslider0 = (FAUSTFLOAT)(2.0f);
}

void instanceClearBeatFX(BeatFX* dsp) {
	/* C99 loop */
	{
		int l0;
		for (l0 = 0; l0 < 2; l0 = faust_wrap_add(l0, 1)) {
			dsp->fVec0[l0] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l1;
		for (l1 = 0; l1 < 2; l1 = faust_wrap_add(l1, 1)) {
			dsp->iVec1[l1] = 0;
		}
	}
	dsp->IOTA0 = 0;
	/* C99 loop */
	{
		int l2;
		for (l2 = 0; l2 < 2048; l2 = faust_wrap_add(l2, 1)) {
			dsp->fVec2[l2] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l5;
		for (l5 = 0; l5 < 2; l5 = faust_wrap_add(l5, 1)) {
			dsp->iRec3[l5] = 0;
		}
	}
	/* C99 loop */
	{
		int l6;
		for (l6 = 0; l6 < 2; l6 = faust_wrap_add(l6, 1)) {
			dsp->iRec2[l6] = 0;
		}
	}
	/* C99 loop */
	{
		int l7;
		for (l7 = 0; l7 < 2; l7 = faust_wrap_add(l7, 1)) {
			dsp->fRec0[l7] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l8;
		for (l8 = 0; l8 < 2; l8 = faust_wrap_add(l8, 1)) {
			dsp->fVec4[l8] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l9;
		for (l9 = 0; l9 < 2; l9 = faust_wrap_add(l9, 1)) {
			dsp->fRec5[l9] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l10;
		for (l10 = 0; l10 < 2; l10 = faust_wrap_add(l10, 1)) {
			dsp->fVec5[l10] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l11;
		for (l11 = 0; l11 < 262144; l11 = faust_wrap_add(l11, 1)) {
			dsp->fVec6[l11] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l12;
		for (l12 = 0; l12 < 262144; l12 = faust_wrap_add(l12, 1)) {
			dsp->fRec4[l12] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l13;
		for (l13 = 0; l13 < 2; l13 = faust_wrap_add(l13, 1)) {
			dsp->iVec7[l13] = 0;
		}
	}
	/* C99 loop */
	{
		int l14;
		for (l14 = 0; l14 < 2; l14 = faust_wrap_add(l14, 1)) {
			dsp->fRec6[l14] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l15;
		for (l15 = 0; l15 < 2; l15 = faust_wrap_add(l15, 1)) {
			dsp->fRec7[l15] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l16;
		for (l16 = 0; l16 < 2; l16 = faust_wrap_add(l16, 1)) {
			dsp->fRec8[l16] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l17;
		for (l17 = 0; l17 < 2; l17 = faust_wrap_add(l17, 1)) {
			dsp->fRec12[l17] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l18;
		for (l18 = 0; l18 < 2; l18 = faust_wrap_add(l18, 1)) {
			dsp->fRec11[l18] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l19;
		for (l19 = 0; l19 < 2; l19 = faust_wrap_add(l19, 1)) {
			dsp->fRec10[l19] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l20;
		for (l20 = 0; l20 < 2; l20 = faust_wrap_add(l20, 1)) {
			dsp->fRec9[l20] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l21;
		for (l21 = 0; l21 < 2; l21 = faust_wrap_add(l21, 1)) {
			dsp->iRec15[l21] = 0;
		}
	}
	/* C99 loop */
	{
		int l22;
		for (l22 = 0; l22 < 2; l22 = faust_wrap_add(l22, 1)) {
			dsp->fRec13[l22] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l23;
		for (l23 = 0; l23 < 2; l23 = faust_wrap_add(l23, 1)) {
			dsp->fRec14[l23] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l24;
		for (l24 = 0; l24 < 2; l24 = faust_wrap_add(l24, 1)) {
			dsp->iRec16[l24] = 0;
		}
	}
	/* C99 loop */
	{
		int l25;
		for (l25 = 0; l25 < 2; l25 = faust_wrap_add(l25, 1)) {
			dsp->iRec17[l25] = 0;
		}
	}
	/* C99 loop */
	{
		int l26;
		for (l26 = 0; l26 < 2048; l26 = faust_wrap_add(l26, 1)) {
			dsp->fVec8[l26] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l29;
		for (l29 = 0; l29 < 2; l29 = faust_wrap_add(l29, 1)) {
			dsp->fRec18[l29] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l30;
		for (l30 = 0; l30 < 2; l30 = faust_wrap_add(l30, 1)) {
			dsp->fRec20[l30] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l31;
		for (l31 = 0; l31 < 2; l31 = faust_wrap_add(l31, 1)) {
			dsp->fRec21[l31] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l32;
		for (l32 = 0; l32 < 2; l32 = faust_wrap_add(l32, 1)) {
			dsp->fRec25[l32] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l33;
		for (l33 = 0; l33 < 2; l33 = faust_wrap_add(l33, 1)) {
			dsp->fRec24[l33] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l34;
		for (l34 = 0; l34 < 2; l34 = faust_wrap_add(l34, 1)) {
			dsp->fRec23[l34] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l35;
		for (l35 = 0; l35 < 2; l35 = faust_wrap_add(l35, 1)) {
			dsp->fRec22[l35] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l36;
		for (l36 = 0; l36 < 2; l36 = faust_wrap_add(l36, 1)) {
			dsp->fRec26[l36] = 0.0f;
		}
	}
	/* C99 loop */
	{
		int l37;
		for (l37 = 0; l37 < 2; l37 = faust_wrap_add(l37, 1)) {
			dsp->fRec27[l37] = 0.0f;
		}
	}
}

void instanceConstantsBeatFX(BeatFX* dsp, int sample_rate) {
	dsp->fSampleRate = sample_rate;
	dsp->fConst0 = fminf(1.92e+05f, fmaxf(5e+01f, (float)(dsp->fSampleRate)));
	dsp->fConst1 = 1.0f / dsp->fConst0;
	dsp->fConst2 = 1.0f - 44.1f / dsp->fConst0;
	dsp->fConst3 = expf(-(333.33334f / dsp->fConst0));
	dsp->fConst4 = 785.3982f / dsp->fConst0;
	dsp->fConst5 = 942.4778f / dsp->fConst0;
	BeatFXSIG1* sig1 = newBeatFXSIG1();
	instanceInitBeatFXSIG1(sig1, sample_rate);
	fillBeatFXSIG1(sig1, 131072, dsp->ftbl1);
	instanceInitBeatFXSIG1(sig1, sample_rate);
	fillBeatFXSIG1(sig1, 131072, dsp->ftbl3);
	deleteBeatFXSIG1(sig1);
}
	
void instanceInitBeatFX(BeatFX* dsp, int sample_rate) {
	instanceConstantsBeatFX(dsp, sample_rate);
	instanceResetUserInterfaceBeatFX(dsp);
	instanceClearBeatFX(dsp);
}

void initBeatFX(BeatFX* dsp, int sample_rate) {
	classInitBeatFX(sample_rate);
	instanceInitBeatFX(dsp, sample_rate);
}

void buildUserInterfaceBeatFX(BeatFX* dsp, UIGlue* ui_interface) {
	ui_interface->openVerticalBox(ui_interface->uiInterface, "beatfx");
	ui_interface->addNumEntry(ui_interface->uiInterface, "effect", &dsp->fEntry0, (FAUSTFLOAT)0.0f, (FAUSTFLOAT)0.0f, (FAUSTFLOAT)7.0f, (FAUSTFLOAT)1.0f);
	ui_interface->addHorizontalSlider(ui_interface->uiInterface, "period", &dsp->fHslider0, (FAUSTFLOAT)2.0f, (FAUSTFLOAT)0.05f, (FAUSTFLOAT)1.2e+02f, (FAUSTFLOAT)0.0001f);
	ui_interface->closeBox(ui_interface->uiInterface);
}

void computeBeatFX(BeatFX* dsp, int count, FAUSTFLOAT** RESTRICT inputs, FAUSTFLOAT** RESTRICT outputs) {
	FAUSTFLOAT* input0 = inputs[0];
	FAUSTFLOAT* input1 = inputs[1];
	FAUSTFLOAT* output0 = outputs[0];
	FAUSTFLOAT* output1 = outputs[1];
	float fSlow0 = (float)(dsp->fEntry0);
	float fSlow1 = 0.35f * (float)(fSlow0 == 0.0f);
	float fSlow2 = (float)(dsp->fHslider0);
	float fSlow3 = 1.0737418e+09f * (dsp->fConst1 / fSlow2);
	float fSlow4 = floorf(fSlow3);
	int iSlow5 = (int)(fSlow4);
	int iSlow6 = (int)(16777216.0f * (fSlow3 - fSlow4));
	float fSlow7 = (float)(fSlow0 == 1.0f);
	float fSlow8 = fminf(fSlow2, 2.0f);
	float fSlow9 = dsp->fConst0 * fSlow8;
	float fSlow10 = 1.0f - fSlow9;
	float fSlow11 = (float)(fSlow0 == 2.0f);
	float fSlow12 = (float)(fSlow0 == 3.0f);
	float fSlow13 = (float)(fSlow0 == 4.0f);
	float fSlow14 = (float)(fSlow0 == 5.0f);
	float fSlow15 = 0.2f * (float)(fSlow0 == 6.0f);
	float fSlow16 = (float)(fSlow0 == 7.0f);
	int iSlow17 = faustmaxi(192, faustmini(131070, (int)(dsp->fConst0 * fSlow2)));
	float fSlow18 = 0.7f * fSlow7;
	/* C99 loop */
	{
		int i0;
		for (i0 = 0; i0 < count; i0 = faust_wrap_add(i0, 1)) {
			float fTemp0 = (float)(input0[i0]);
			dsp->fVec0[0] = fTemp0;
			dsp->iVec1[0] = 1;
			float fTemp1 = fTemp0 + 0.5f * dsp->fRec0[1];
			dsp->fVec2[dsp->IOTA0 & 2047] = fTemp1;
			int iTemp2 = faust_wrap_sub(1, dsp->iVec1[1]);
			int iTemp3 = faust_wrap_add(iSlow6, dsp->iRec3[1]);
			dsp->iRec3[0] = ((iTemp2) ? 0 : iTemp3 & 16777215);
			dsp->iRec2[0] = ((iTemp2) ? 0 : (faust_wrap_add(iSlow5, faust_wrap_add(dsp->iRec2[1], iTemp3 >> 24))) & 1073741823);
			float fTemp4 = (float)(dsp->iRec2[0] >> 6);
			int iTemp5 = faustmaxi(0, faustmini((int)(0.00390625f * fTemp4), 65535));
			float fTemp6 = 1.0f + ftbl0BeatFXSIG0[iTemp5];
			float fTemp7 = dsp->fConst0 * (0.001f + 0.004f * fTemp6);
			int iTemp8 = (int)(fminf(4097.0f, fmaxf(-1.0f, fTemp7)));
			float fTemp9 = floorf(fTemp7);
			dsp->fRec0[0] = dsp->fVec2[(faust_wrap_sub(dsp->IOTA0, faustmini(4097, faustmaxi(0, iTemp8)))) & 2047] * (1.0f - fTemp7 + fTemp9) + (fTemp7 - fTemp9) * dsp->fVec2[(faust_wrap_sub(dsp->IOTA0, faustmini(4097, faustmaxi(0, faust_wrap_add(1, iTemp8))))) & 2047];
			dsp->fVec4[0] = fSlow8;
			dsp->fRec5[0] = dsp->fConst2 * (fminf(3.4028235e+38f, -(dsp->fConst0 * (fSlow8 - dsp->fVec4[1]))) + dsp->fRec5[1]);
			float fTemp10 = fSlow9 + dsp->fRec5[0];
			float fTemp11 = floorf(fTemp10);
			float fTemp12 = fSlow10 - dsp->fRec5[0] + fTemp11;
			float fTemp13 = (float)(input1[i0]);
			dsp->fVec5[0] = fTemp13;
			int iTemp14 = (int)(fminf(131073.0f, fmaxf(-1.0f, fTemp10)));
			int iTemp15 = faustmini(131073, faustmaxi(0, iTemp14));
			float fTemp16 = fSlow9 - fTemp11 + dsp->fRec5[0];
			int iTemp17 = faustmini(131073, faustmaxi(0, faust_wrap_add(1, iTemp14)));
			float fTemp18 = 0.5f * (fTemp0 + fTemp13) + 0.49f * (dsp->fRec4[(faust_wrap_sub(dsp->IOTA0, faust_wrap_add(1, iTemp15))) & 262143] * fTemp12 + fTemp16 * dsp->fRec4[(faust_wrap_sub(dsp->IOTA0, faust_wrap_add(1, iTemp17))) & 262143]);
			dsp->fVec6[dsp->IOTA0 & 262143] = fTemp18;
			dsp->fRec4[dsp->IOTA0 & 262143] = fTemp12 * dsp->fVec6[(faust_wrap_sub(dsp->IOTA0, iTemp15)) & 262143] + fTemp16 * dsp->fVec6[(faust_wrap_sub(dsp->IOTA0, iTemp17)) & 262143];
			float fTemp19 = 5.9604645e-08f * fTemp4;
			int iTemp20 = fTemp19 < 0.5f;
			dsp->iVec7[0] = iTemp20;
			dsp->fRec6[0] = dsp->fConst3 * (dsp->fRec6[1] + fminf(3.4028235e+38f, (float)(faust_wrap_sub(dsp->iVec7[1], iTemp20))));
			float fTemp21 = fSlow11 * (-1.0f + (float)(iTemp20) + dsp->fRec6[0]);
			float fTemp22 = 0.5f * fTemp6;
			float fTemp23 = tanf(fmaxf(0.0f, fminf(dsp->fConst4 * powf(32.0f, fTemp22), 1.5676547f)));
			float fTemp24 = 0.5f + fTemp23;
			float fTemp25 = fminf(3.4028235e+38f, 1.0f / (1.0f + fTemp23 * fTemp24));
			float fTemp26 = fTemp23 * (fTemp0 - (fTemp24 * dsp->fRec7[1] + dsp->fRec8[1])) * fTemp25;
			dsp->fRec7[0] = dsp->fRec7[1] + 2.0f * fTemp26;
			float fTemp27 = dsp->fRec7[1] + fTemp26;
			dsp->fRec8[0] = dsp->fRec8[1] + 2.0f * fTemp23 * fTemp27;
			float fTemp28 = tanf(dsp->fConst5 * powf(1e+01f, fTemp22));
			float fTemp29 = -1.0f + fTemp28;
			float fTemp30 = 1.0f + fTemp28;
			dsp->fRec12[0] = dsp->fVec0[1] - fTemp29 * (dsp->fRec12[1] - fTemp0) / fTemp30;
			dsp->fRec11[0] = dsp->fRec12[1] - fTemp29 * (dsp->fRec11[1] - dsp->fRec12[0]) / fTemp30;
			dsp->fRec10[0] = dsp->fRec11[1] - fTemp29 * (dsp->fRec10[1] - dsp->fRec11[0]) / fTemp30;
			dsp->fRec9[0] = dsp->fRec10[1] - fTemp29 * (dsp->fRec9[1] - dsp->fRec10[0]) / fTemp30;
			float fTemp31 = tanf(fmaxf(0.0f, fminf(dsp->fConst5 * powf(46.666668f, fTemp19), 1.5676547f)));
			int iTemp32 = faust_wrap_mul(1103515245, faust_wrap_add(12345, dsp->iRec15[1]));
			dsp->iRec15[0] = faust_wrap_mul(1103515245, faust_wrap_add(12345, iTemp32));
			float fTemp33 = 1.0f + fTemp31;
			float fTemp34 = fminf(3.4028235e+38f, 1.0f / (1.0f + fTemp31 * fTemp33));
			float fTemp35 = fTemp31 * (4.656613e-10f * (float)(dsp->iRec15[0]) - (fTemp33 * dsp->fRec13[1] + dsp->fRec14[1])) * fTemp34;
			dsp->fRec13[0] = dsp->fRec13[1] + 2.0f * fTemp35;
			float fTemp36 = fTemp31 * (dsp->fRec13[1] + fTemp35);
			dsp->fRec14[0] = dsp->fRec14[1] + 2.0f * fTemp36;
			int iTemp37 = faust_wrap_add(1, dsp->iRec16[1]);
			int iTemp38 = iTemp37 >= (faust_wrap_mul(4, dsp->iRec17[1]));
			dsp->iRec16[0] = ((iTemp38) ? 0 : iTemp37);
			dsp->iRec17[0] = ((iTemp38) ? iSlow17 : dsp->iRec17[1]);
			int iTemp39 = dsp->iRec16[0] < dsp->iRec17[0];
			int iTemp40 = dsp->iRec16[0] % faustmaxi(1, dsp->iRec17[0]);
			int iTemp41 = faustmaxi(0, faustmini(((iTemp39) ? iTemp40 : 131071), 131071));
			dsp->ftbl1[iTemp41] = fTemp0;
			int iTemp42 = faustmaxi(0, faustmini(iTemp40, 131071));
			float fTemp43 = fminf(1.0f, 0.010416667f * (float)(faustmini(iTemp40, faust_wrap_sub(dsp->iRec17[0], iTemp40))));
			output0[i0] = (FAUSTFLOAT)(fSlow1 * dsp->fRec0[0] + fSlow7 * dsp->fRec4[dsp->IOTA0 & 262143] + fTemp0 * (fTemp21 + fSlow12 * (-1.0f + fminf(1.0f, 2.0f * (1.0f - fTemp22)))) + fSlow13 * (0.5f * fTemp27 - fTemp0) + fSlow14 * (0.5f * (fTemp0 + dsp->fRec9[0]) - fTemp0) + fSlow15 * (dsp->fRec14[1] + fTemp36) + fSlow16 * (((iTemp39) ? fTemp0 : dsp->ftbl1[iTemp42]) * fTemp43 - fTemp0));
			float fTemp44 = fTemp13 + 0.5f * dsp->fRec18[1];
			dsp->fVec8[dsp->IOTA0 & 2047] = fTemp44;
			float fTemp45 = 1.0f + ftbl2BeatFXSIG2[iTemp5];
			float fTemp46 = dsp->fConst0 * (0.001f + 0.004f * fTemp45);
			int iTemp47 = (int)(fminf(4097.0f, fmaxf(-1.0f, fTemp46)));
			float fTemp48 = floorf(fTemp46);
			dsp->fRec18[0] = dsp->fVec8[(faust_wrap_sub(dsp->IOTA0, faustmini(4097, faustmaxi(0, iTemp47)))) & 2047] * (1.0f - fTemp46 + fTemp48) + (fTemp46 - fTemp48) * dsp->fVec8[(faust_wrap_sub(dsp->IOTA0, faustmini(4097, faustmaxi(0, faust_wrap_add(1, iTemp47))))) & 2047];
			float fTemp49 = fTemp23 * fTemp25 * (fTemp13 - (fTemp24 * dsp->fRec20[1] + dsp->fRec21[1]));
			dsp->fRec20[0] = dsp->fRec20[1] + 2.0f * fTemp49;
			float fTemp50 = dsp->fRec20[1] + fTemp49;
			dsp->fRec21[0] = dsp->fRec21[1] + 2.0f * fTemp23 * fTemp50;
			float fTemp51 = tanf(dsp->fConst5 * powf(1e+01f, 0.5f * fTemp45));
			float fTemp52 = -1.0f + fTemp51;
			float fTemp53 = 1.0f + fTemp51;
			dsp->fRec25[0] = dsp->fVec5[1] - fTemp52 * (dsp->fRec25[1] - fTemp13) / fTemp53;
			dsp->fRec24[0] = dsp->fRec25[1] - fTemp52 * (dsp->fRec24[1] - dsp->fRec25[0]) / fTemp53;
			dsp->fRec23[0] = dsp->fRec24[1] - fTemp52 * (dsp->fRec23[1] - dsp->fRec24[0]) / fTemp53;
			dsp->fRec22[0] = dsp->fRec23[1] - fTemp52 * (dsp->fRec22[1] - dsp->fRec23[0]) / fTemp53;
			float fTemp54 = fTemp31 * fTemp34 * (4.656613e-10f * (float)(iTemp32) - (fTemp33 * dsp->fRec26[1] + dsp->fRec27[1]));
			dsp->fRec26[0] = dsp->fRec26[1] + 2.0f * fTemp54;
			float fTemp55 = fTemp31 * (dsp->fRec26[1] + fTemp54);
			dsp->fRec27[0] = dsp->fRec27[1] + 2.0f * fTemp55;
			dsp->ftbl3[iTemp41] = fTemp13;
			output1[i0] = (FAUSTFLOAT)(fSlow1 * dsp->fRec18[0] + fSlow18 * (fTemp12 * dsp->fRec4[(faust_wrap_sub(dsp->IOTA0, iTemp15)) & 262143] + fTemp16 * dsp->fRec4[(faust_wrap_sub(dsp->IOTA0, iTemp17)) & 262143]) + fTemp13 * (fTemp21 + fSlow12 * (-1.0f + fminf(1.0f, fTemp6))) + fSlow13 * (0.5f * fTemp50 - fTemp13) + fSlow14 * (0.5f * (fTemp13 + dsp->fRec22[0]) - fTemp13) + fSlow15 * (dsp->fRec27[1] + fTemp55) + fSlow16 * (fTemp43 * ((iTemp39) ? fTemp13 : dsp->ftbl3[iTemp42]) - fTemp13));
			dsp->fVec0[1] = dsp->fVec0[0];
			dsp->iVec1[1] = dsp->iVec1[0];
			dsp->IOTA0 = faust_wrap_add(dsp->IOTA0, 1);
			dsp->iRec3[1] = dsp->iRec3[0];
			dsp->iRec2[1] = dsp->iRec2[0];
			dsp->fRec0[1] = dsp->fRec0[0];
			dsp->fVec4[1] = dsp->fVec4[0];
			dsp->fRec5[1] = dsp->fRec5[0];
			dsp->fVec5[1] = dsp->fVec5[0];
			dsp->iVec7[1] = dsp->iVec7[0];
			dsp->fRec6[1] = dsp->fRec6[0];
			dsp->fRec7[1] = dsp->fRec7[0];
			dsp->fRec8[1] = dsp->fRec8[0];
			dsp->fRec12[1] = dsp->fRec12[0];
			dsp->fRec11[1] = dsp->fRec11[0];
			dsp->fRec10[1] = dsp->fRec10[0];
			dsp->fRec9[1] = dsp->fRec9[0];
			dsp->iRec15[1] = dsp->iRec15[0];
			dsp->fRec13[1] = dsp->fRec13[0];
			dsp->fRec14[1] = dsp->fRec14[0];
			dsp->iRec16[1] = dsp->iRec16[0];
			dsp->iRec17[1] = dsp->iRec17[0];
			dsp->fRec18[1] = dsp->fRec18[0];
			dsp->fRec20[1] = dsp->fRec20[0];
			dsp->fRec21[1] = dsp->fRec21[0];
			dsp->fRec25[1] = dsp->fRec25[0];
			dsp->fRec24[1] = dsp->fRec24[0];
			dsp->fRec23[1] = dsp->fRec23[0];
			dsp->fRec22[1] = dsp->fRec22[0];
			dsp->fRec26[1] = dsp->fRec26[0];
			dsp->fRec27[1] = dsp->fRec27[0];
		}
	}
}

#ifdef __cplusplus
}
#endif

#endif
