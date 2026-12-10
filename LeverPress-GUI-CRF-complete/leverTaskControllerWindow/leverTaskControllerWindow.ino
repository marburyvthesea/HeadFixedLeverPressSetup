/*
  leverTaskControllerWindow - UNO R4 WiFi, Serial 115200, newline commands.
  Lever 1: NO=2 NC=3; lever 2: NO=9 NC=10. Both COM -> GND.
  Buzzer=5. Pin 7 -> active-HIGH external solenoid driver.
  NEVER connect the 24 V valve directly to an Arduino pin.

  Opt-in trial-buffered press logging (TRIAL/WINDOW/RI/CRF):
    Configure SET_TASK first, then SET_PRESS_LOG,BATCH.
    -> ACK_PRESS_LOG,BATCH,1024,<solenoidMs>. OFF restores the legacy protocol.
    No USB output occurs during a timed batch trial or its reward pulse.
    Both levers' in-trial timestamps are retained in 1024 uint32 words (4 KiB).
    packedWord = (elapsedMs << 1) | (leverId - 1). Raw time is startMs+elapsedMs
    modulo 2^32. Intertrial presses are neither captured nor rewarded.
    GET_BATCH -> BATCH_EMPTY, or after hardware is quiet:
      BATCH_READY,<trial>,<stored>,<dropped>,<completed>,<water>,<acknowledged>
    GET_META,<trial> -> META,<trial>,<startMs>,<endMs>
    GET_COUNTS,<trial> -> COUNTS,<trial>,<lever1>,<lever2>,<activeCount>
    GET_WINDOW,<trial> -> WINDOW,<trial>,<startOffsetMs>,<endOffsetMs>
    GET_CONTEXT,<trial> -> CONTEXT,<trial>,<TRIAL|WINDOW|RI|CRF>,<activeLevers>,<solenoidMs>
    GET_PRESS,<trial>,<1-based first> -> PRESS_DATA,<trial>,<first>,<word1>[,<word2>,<word3>,<word4>]
      Returns up to four consecutive packed words (the final page may be short).
    ACK_BATCH,<trial> -> ACK_BATCH,<trial>; retain data until the next BATCH trial.
    All pull responses are single lines shorter than 64 bytes including CRLF.
    The host keeps only one command outstanding, checkpoints data, ACKs it,
    then sends CONTINUE. Reads/ACKs are idempotent. Unacknowledged data blocks
    reconfiguration and a new session; read it before reusing the controller.
    STOP cancels any pending GET_BATCH and acknowledges after the pulse closes.
    Buffer overflow aborts the incomplete trial without reward, stops the
    session and preserves stored words/counts with a nonzero dropped count.
    RAM is volatile: resetting/powering off the board loses retained data.
    Legacy IMMEDIATE/OMISSION and OFF task behavior are unchanged.

  GUI hardware checks (stopped only, same firmware):
    GET_CAPABILITIES -> CAPABILITIES,GUI1,<solenoidMs>
    GET_LEVERS -> LEVERS,<state1>,<state2>,<no1>,<nc1>,<no2>,<nc2>,<prime>,<solenoidMs>
      Nine tokens; states RELEASED/PRESSED/INVALID, contacts 1=closed to GND.
      These are instantaneous GPIO readings for wiring checks, not task events.
    SET_PRIME,ON / OFF -> ACK_PRIME,ON / OFF
      ON opens the manual valve without counting a reward; repeat ON within
      2000 ms to renew the hold. STOP or watchdog expiry closes it immediately.
      START rejects while priming. Hardware commands never run during tasks.
    SET_PRESS_LOG,EVENTS -> ACK_PRESS_LOG,EVENTS (OMISSION only)
      Opt-in OMISSION_PRESS,<trial>,<leverId>,<ArduinoMs> for every in-interval
      press, before the legacy selected-lever reset messages. OFF or SET_TASK
      disables these events. TRIAL/WINDOW BATCH records are unchanged.

  Configure while stopped:
    SET_TASK,IMMEDIATE / TRIAL / WINDOW / OMISSION / VI / RI / CRF -> ACK_TASK,<task>
    SET_ACTIVE,BOTH / LEVER1 / LEVER2 -> ACK_ACTIVE,<selection>
    SET_TRIAL,<windowMs>,<pauseMs>,<buzzerMs>,<frequencyHz>
      -> ACK_TRIAL,<same four values>
    SET_WINDOW,<startMinMs>,<startMaxMs>,<lengthMinMs>,<lengthMaxMs>,<seed>
      -> ACK_WINDOW,<same five values>. Send AFTER SET_TRIAL.
    Bounds: startMax+lengthMax <= trial duration, lengthMin >= 1 ms.
    Seed: integer 1..2147483646. WINDOW settings required before START.
    SET_OMISSION,<intervalMs>,<resetDelayMs>,<rewardPauseMs>,<buzzerMs>,<frequencyHz>
      -> ACK_OMISSION,<same five values>. OMISSION settings required before START.
    SET_OMISSION_LIMITS,<rewardCount>,<sessionDurationMs>
      -> ACK_OMISSION_LIMITS,<same two values>. Unsigned integers: rewardCount
      <= 4294967295, duration <= 2147483647 ms; 0 disables either limit.
      Optional, cleared by SET_TASK for legacy scripts.
      Counts commanded omission rewards only; priming and presses do not count.
  START -> ACK_START. STOP -> ACK_STOP after current pulse finishes.
  CONTINUE -> ACK_CONTINUE,<last trial number> (TRIAL/WINDOW/RI/CRF modes only).

  IMMEDIATE: PRESS,<number>,<leverId>,<waterCommanded>,<pressDetectionMs>
  TRIAL: TRIAL_START,<number>,<startMs>
    TRIAL_END,<number>,<total>,<sawActive>,<water>,<lever1>,<lever2>,
              <activeCount>,<startMs>,<endMs>
    TRIAL_ABORT: same fields, but water=0 and an incomplete window.
  WINDOW: WINDOW_START,<number>,<startMs>,<windowStartOffsetMs>,<windowEndOffsetMs>
    WINDOW_END / WINDOW_ABORT: the same 10 TRIAL fields, followed by:
      <windowStartOffsetMs>,<windowEndOffsetMs>,
      <earlyL1>,<earlyL2>,<windowL1>,<windowL2>,<lateL1>,<lateL2>
    activeCount/sawActive in WINDOW mean SELECTED-lever presses INSIDE
    [windowStart,windowEnd). Both levers are counted across the full trial.
    Start and length are drawn independently, uniformly in integer ms.
    There is only the trial-onset buzzer; no extra cue at window onset.
  OMISSION: INTERVAL_START,<number>,<startMs>
    Selected-lever press before the deadline:
      LEVER_PRESS,<number>,<leverId>,<pressDetectionMs>
      INTERVAL_RESET,<number>
      INTERVAL_END,<number>,RESET,<totalPressCount>
    No selected-lever press for the full interval:
      REWARD,<number>
      INTERVAL_END,<number>,REWARD,<totalPressCount>
    STOP during an interval:
      INTERVAL_END,<number>,ABORT,<totalPressCount>
    OMISSION intervals restart automatically after the configured reset or
    reward pause; MATLAB does not send CONTINUE in this mode. Both levers are
    counted, but only SET_ACTIVE-selected lever presses reset the interval.
    An enabled limit stops the session with OMISSION_STOP,REWARD_LIMIT or
    OMISSION_STOP,TIME_LIMIT after the final INTERVAL_END, before ACK_STOP.
    The duration starts at a new START and is not extended by presses. Any
    already-started reward pulse finishes before ACK_STOP; no next interval.
  Water=1 means valve commanded on, NOT measured flow.

  RI (random interval with a trial-onset buzzer; ported from leverTaskControllerRI):
    SET_TASK,RI, then SET_TRIAL,<capMs>,<pauseMs>,<buzzerMs>,<frequencyHz>, then
    SET_RI,<meanIntervalMs>,<seed> -> ACK_RI,<same two values>.
      Bounds: 100 <= meanIntervalMs <= capMs, seed 1..2147483646. SET_TRIAL
      clears the RI settings, so send SET_RI after it. Required before START.
    Each trial opens with the buzzer and draws an arming latency from an
    exponential distribution with mean meanIntervalMs, censored at capMs (the
    SET_TRIAL duration). Arming is SILENT: no tone, no pin change and no serial
    output mark it. The first fresh selected-lever press at or after arming
    opens the valve IMMEDIATELY and ends the trial. Earlier presses have no
    consequence and do not reset the timer. Once armed, the reward stays
    available until the cap; a trial that reaches the cap ends without reward.
    The arming hazard is constant at 1/meanIntervalMs inside a trial. Draws at
    or beyond the cap never arm; they are neither resampled nor forced to arm.
    Keep capMs >= 4x the mean to make such trials uncommon (8x is better).
    The pause starts when the pulse finishes (or at the cap); CONTINUE enables
    the next buzzer and a fresh draw.
    Logging OFF (legacy records, as in leverTaskControllerRI):
      RI_START,<number>,<startMs>,<armOffsetMs>
      RI_END / RI_ABORT: the 10 TRIAL fields, followed by
        <armOffsetMs>,<harvestOffsetMs>,<preArmL1>,<preArmL2>,<postArmL1>,<postArmL2>
      armOffsetMs equals capMs when the draw exceeded the cap (never armed).
      harvestOffsetMs is 0 unless water=1. activeCount is 1 for a harvest.
    SET_PRESS_LOG,BATCH (used by the GUI): no USB output during the trial or the
      reward pulse; both levers' in-trial press times are buffered as in
      TRIAL/WINDOW. GET_WINDOW returns <armOffsetMs>,<capMs>; GET_CONTEXT
      reports RI; GET_META's endMs is the harvesting press for a rewarded trial.

  VI (variable interval; Manusky et al. 2026 / Otis-lab REACHER operant_VI):
    SET_TASK,VI -> ACK_TASK,VI
    SET_VI,<intervalMs>,<toneMs>,<toneHz>,<rewardDelayMs>,<timeoutMs>,<seed>
      -> ACK_VI,<same six values>. Required before START.
      Bounds: 1000 <= intervalMs <= 3600000; toneMs and rewardDelayMs <= intervalMs;
      31 <= toneHz <= 20000; timeoutMs <= 3600000; seed 1..2147483646.
    Schedule (free-running, no trials, no trial-onset cue, no CONTINUE):
      Fixed cycles of intervalMs run back to back from START. In each cycle the
      reward becomes available at a uniform random integer offset in
      [0, intervalMs-1] and stays available until that cycle ends. The first
      selected-lever press at or after the offset starts the tone at once and
      opens the valve rewardDelayMs after the press. At most one reward per
      cycle; an uncollected reward is lost when the cycle ends. A nonzero
      timeoutMs makes selected-lever presses within timeoutMs of a rewarded
      press ineffective (0 disables the timeout).
    VI_CYCLE,<cycle>,<cycleStartMs>,<availableOffsetMs>
    VI_PRESS,<pressNumber>,<leverId>,<class>,<cycle>,<pressDetectionMs>
      class: REWARD (earned), EARLY (before the offset), LATE (reward already
      taken this cycle), TIMEOUT, UNSELECTED (lever not in SET_ACTIVE).
      Every debounced press of either lever during the session is reported.
    VI_REWARD,<rewardNumber>,<pressNumber>,<cycle>,<pressMs>,<valveOpenMs>
      Sent when the valve opens. Pulses never overlap; a pulse due while the
      valve is busy opens after it closes plus the closed gap.
    STOP: VI_REWARD_CANCELLED,<pressNumber>,<cycle>,<pressMs> for each earned
      reward whose valve had not opened, then
      VI_END,<cycle>,<stopMs>,<presses>,<earned>,<valveOpens>,<cancelled>,
      then ACK_STOP after any open pulse finishes.
    VI lines are sent live, as in IMMEDIATE/OMISSION; BATCH does not apply.

  CRF (cued continuous reinforcement):
    SET_TASK,CRF, then SET_CRF,<pauseMs>,<buzzerMs>,<frequencyHz>
      -> ACK_CRF,<same three values>. Pause and buzzer are 0..3600000 ms;
      frequency is 31..20000 Hz. Explicit CRF configuration is required at START.
    At each buzzer ONSET the selected lever is immediately armed; there is no
    random delay or trial deadline. The first fresh selected-lever press opens
    the valve immediately and ends the cycle. Inactive presses are counted
    without changing availability. A held lever must be released and pressed
    again. Presses after collection and during the pause are not captured.
    The programmed CRF cue continues after collection; STOP silences it. A new
    cue replaces an earlier tone if its duration extends beyond a full cycle.
    The pause starts when the pulse closes. CONTINUE after a saved/ACKed BATCH
    permits the next buzzer; host readout can extend this minimum pause.
    BATCH is silent until the reward pulse closes (as in RI). GET_CONTEXT
    reports CRF; GET_WINDOW returns 0,0 to denote an unlimited response window;
    GET_META endMs is the harvesting detection or STOP/overflow abort time.
    Logging OFF: CRF_START,<number>,<startMs>; CRF_END/CRF_ABORT followed by
    the standard ten trial fields. No reward is delivered at an elapsed deadline.

  In TRIAL/WINDOW modes, a completed trial earns ONE reward if activeCount > 0.
  Their pause starts after reward completion, or after an unrewarded trial;
  MATLAB sends CONTINUE to enable the next trial.
  STOP aborts incomplete trials without reward. Pending immediate presses
  are logged with water=0 on STOP. Held levers do not repeat.
*/
#include <Arduino.h>
#include <string.h>
#include <stdint.h>
#include <math.h>

const byte buzzerPin = 5;
const byte solenoidPin = 7;
const unsigned long debounceMs = 10;
const unsigned long solenoidMs = 250; // Preserve the user's currently uploaded rig calibration.
const unsigned long valveClosedGapMs = 50;
const unsigned long primeWatchdogMs = 2000;

enum TaskMode { IMMEDIATE, TRIAL, WINDOW, OMISSION, VI, RI, CRF };
enum TrialState {
  NO_TRIAL,
  TRIAL_RUNNING,
  WAIT_REWARD,
  TRIAL_GAP,
  OMISSION_RESET_GAP,
  OMISSION_REWARD_GAP
};
enum LeverState { RELEASED, PRESSED, INVALID };

struct Lever {
  byte noPin, ncPin, id;
  LeverState raw;
  unsigned long changedAt;
  bool armed;
};
struct PressEvent {
  unsigned long number, detectedAt;
  byte leverId;
  bool eligible;
};

Lever lever1 = {2, 3, 1, INVALID, 0, false};
Lever lever2 = {9, 10, 2, INVALID, 0, false};
TaskMode taskMode = IMMEDIATE;
TrialState trialState = NO_TRIAL;
byte activeLever = 0; // 0=BOTH, 1=LEVER1, 2=LEVER2
bool sessionActive = false, stopPending = false;
bool valveActive = false, valveGapActive = false;
bool primeActive = false;
unsigned long primeRenewedAt = 0;
bool omissionPressEvents = false;
unsigned long valveStartedAt = 0, valveClosedAt = 0;
unsigned long trialWindowMs = 15000, trialPauseMs = 1000;
unsigned long buzzerMs = 500, buzzerHz = 4000;
unsigned long trialNumber = 0, trialStartedAt = 0, trialGapStartedAt = 0;
unsigned long trialLever1 = 0, trialLever2 = 0, trialActivePresses = 0;
bool continueRequested = false;
unsigned long windowStartMinMs = 1000, windowStartMaxMs = 8000;
unsigned long windowLengthMinMs = 2000, windowLengthMaxMs = 5000;
unsigned long windowSeed = 1;
uint32_t windowRngState = 1;
unsigned long windowStartOffsetMs = 0, windowEndOffsetMs = 0;
unsigned long earlyL1 = 0, earlyL2 = 0, windowL1 = 0, windowL2 = 0;
unsigned long lateL1 = 0, lateL2 = 0;
bool windowConfigured = false;
unsigned long omissionIntervalMs = 20000;
unsigned long omissionResetDelayMs = 1000;
unsigned long omissionRewardPauseMs = 1000;
unsigned long omissionBuzzerMs = 500;
unsigned long omissionBuzzerHz = 4000;
bool omissionConfigured = false;
uint32_t omissionRewardLimit = 0, omissionSessionDurationMs = 0;
uint32_t omissionRewards = 0, omissionSessionStartedAt = 0;

// Random-interval task with a trial-onset buzzer (see header).
unsigned long riMeanIntervalMs = 30000, riSeed = 1;
unsigned long riArmOffsetMs = 0, riHarvestOffsetMs = 0;
unsigned long preArmL1 = 0, preArmL2 = 0, postArmL1 = 0, postArmL2 = 0;
bool riConfigured = false, riHarvested = false;
// Cued continuous reinforcement: no arming delay or trial deadline.
bool crfConfigured = false;

// Trial-structured tasks that share CONTINUE and the BATCH press buffer.
bool batchTask() {
  return taskMode == TRIAL || taskMode == WINDOW || taskMode == RI || taskMode == CRF;
}

// Variable-interval task (see header). Defaults follow Manusky et al. 2026:
// VI30, 1 s 8 kHz tone at the rewarded press, reward at tone offset, no timeout.
enum ViPressClass { VI_REWARDED, VI_EARLY, VI_LATE, VI_TIMEOUT, VI_UNSELECTED };
struct ViReward { unsigned long pressNumber, cycle, pressMs; };
const byte viRewardCapacity = 4;
unsigned long viIntervalMs = 30000, viToneMs = 1000, viToneHz = 8000;
unsigned long viRewardDelayMs = 1000, viTimeoutMs = 0, viSeed = 1;
bool viConfigured = false;
unsigned long viCycle = 0, viCycleStartedAt = 0, viAvailableOffsetMs = 0;
bool viRewardTaken = false, viTimeoutActive = false;
unsigned long viTimeoutStartedAt = 0;
unsigned long viPressCount = 0, viRewardsEarned = 0, viValveOpens = 0;
ViReward viPending[viRewardCapacity];
byte viPendingHead = 0, viPendingCount = 0;

const uint16_t batchCapacity = 1024;
uint32_t batchPressWords[batchCapacity];
uint16_t batchPressCount = 0;
unsigned long batchDropped = 0;
bool batchLogging = false;
bool batchReadPending = false;
uint32_t batchReadTarget = 0;
const char *batchDeferredError = nullptr;
struct BatchSnapshot {
  bool valid, acknowledged, completed, water;
  uint32_t trial, startMs, endMs;
  unsigned long lever1, lever2, active;
  unsigned long windowStart, windowEnd;
  TaskMode mode;
  byte selected;
};
BatchSnapshot batchSnapshot = {};

bool batchCritical() {
  return batchLogging && batchTask() &&
         (trialState == TRIAL_RUNNING || valveActive);
}

void freezeBatch(bool completed, bool water, unsigned long nowMs) {
  batchSnapshot.valid = true;
  batchSnapshot.acknowledged = false;
  batchSnapshot.completed = completed;
  batchSnapshot.water = water;
  batchSnapshot.trial = (uint32_t)trialNumber;
  batchSnapshot.startMs = (uint32_t)trialStartedAt;
  batchSnapshot.endMs = (uint32_t)nowMs;
  batchSnapshot.lever1 = trialLever1;
  batchSnapshot.lever2 = trialLever2;
  batchSnapshot.active = trialActivePresses;
  batchSnapshot.windowStart = taskMode == WINDOW ? windowStartOffsetMs :
                              (taskMode == RI ? riArmOffsetMs : 0);
  batchSnapshot.windowEnd = taskMode == WINDOW ? windowEndOffsetMs :
                            (taskMode == CRF ? 0 : trialWindowMs);
  batchSnapshot.mode = taskMode;
  batchSnapshot.selected = activeLever;
}

void captureBatchPress(byte id, unsigned long nowMs) {
  if (!batchLogging) return;
  unsigned long elapsedMs = nowMs - trialStartedAt;
  if (batchPressCount < batchCapacity) {
    batchPressWords[batchPressCount++] = ((uint32_t)elapsedMs << 1) | (uint32_t)(id - 1);
    return;
  }
  // Stop without any Serial call. The triggering press remains in counters,
  // but is explicitly reported as a lost timestamp in the immutable snapshot.
  batchDropped++;
  freezeBatch(false, false, nowMs);
  noTone(buzzerPin);
  sessionActive = false;
  trialState = NO_TRIAL;
  continueRequested = false;
}

const char *activeName(byte selection) {
  return selection == 1 ? "LEVER1" : (selection == 2 ? "LEVER2" : "BOTH");
}

void printBatchReady() {
  if (!batchSnapshot.valid) {
    Serial.println(F("BATCH_EMPTY"));
    return;
  }
  Serial.print(F("BATCH_READY,")); Serial.print(batchSnapshot.trial);
  Serial.print(','); Serial.print(batchPressCount);
  Serial.print(','); Serial.print(batchDropped);
  Serial.print(','); Serial.print(batchSnapshot.completed ? 1 : 0);
  Serial.print(','); Serial.print(batchSnapshot.water ? 1 : 0);
  Serial.print(','); Serial.println(batchSnapshot.acknowledged ? 1 : 0);
}

void serviceBatchReplies() {
  if (batchCritical()) return;
  if (batchDeferredError != nullptr) {
    Serial.print(F("ERROR,")); Serial.println(batchDeferredError);
    batchDeferredError = nullptr;
  }
  if (batchReadPending && batchSnapshot.valid && batchSnapshot.trial == batchReadTarget) {
    batchReadPending = false;
    printBatchReady();
  }
}


// xorshift32 has a nonzero state and generates 1..UINT32_MAX.
// Rejection sampling avoids modulo bias for integer-millisecond ranges.
unsigned long drawWindowValue(unsigned long low, unsigned long high) {
  uint32_t span = (uint32_t)(high - low + 1UL);
  uint32_t limit = UINT32_MAX - (UINT32_MAX % span);
  uint32_t value;
  do {
    windowRngState ^= windowRngState << 13;
    windowRngState ^= windowRngState >> 17;
    windowRngState ^= windowRngState << 5;
    value = windowRngState - 1U;
  } while (value >= limit);
  return low + value % span;
}

// Same generator, mapped strictly into (0,1) for the exponential transform.
// Double precision avoids rounding a large uint32 state to exactly 1.0.
double drawUnitInterval() {
  windowRngState ^= windowRngState << 13;
  windowRngState ^= windowRngState >> 17;
  windowRngState ^= windowRngState << 5;
  return ((double)windowRngState + 0.5) / 4294967296.0;
}

// Exponential with the given mean, censored at capMs. Returning capMs means
// the trial ends before the schedule ever arms.
unsigned long drawExponentialMs(unsigned long meanMs, unsigned long capMs) {
  double x = -(double)meanMs * log(drawUnitInterval());
  if (!(x < (double)capMs)) return capMs;
  return (unsigned long)x;
}

const byte queueCapacity = 32;
PressEvent pressQueue[queueCapacity];
byte queueHead = 0, queueTail = 0, queueCount = 0;
unsigned long pressNumber = 0;
char commandBuffer[80];
byte commandLength = 0;
bool commandOverflow = false;

bool isActiveLever(byte id) {
  return activeLever == 0 || activeLever == id;
}

void closePriming() {
  primeActive = false;
  // A manual OFF/STOP must not truncate a task reward pulse.
  if (!valveActive) digitalWrite(solenoidPin, LOW);
}

void servicePriming(unsigned long nowMs) {
  if (primeActive && nowMs - primeRenewedAt >= primeWatchdogMs) closePriming();
}

const char *contactState(bool noClosed, bool ncClosed) {
  if (noClosed && !ncClosed) return "PRESSED";
  if (!noClosed && ncClosed) return "RELEASED";
  return "INVALID";
}

void printLevers() {
  bool no1 = digitalRead(lever1.noPin) == LOW;
  bool nc1 = digitalRead(lever1.ncPin) == LOW;
  bool no2 = digitalRead(lever2.noPin) == LOW;
  bool nc2 = digitalRead(lever2.ncPin) == LOW;
  Serial.print(F("LEVERS,")); Serial.print(contactState(no1, nc1));
  Serial.print(','); Serial.print(contactState(no2, nc2));
  Serial.print(','); Serial.print(no1 ? 1 : 0);
  Serial.print(','); Serial.print(nc1 ? 1 : 0);
  Serial.print(','); Serial.print(no2 ? 1 : 0);
  Serial.print(','); Serial.print(nc2 ? 1 : 0);
  Serial.print(','); Serial.print(primeActive ? 1 : 0);
  Serial.print(','); Serial.println(solenoidMs);
}

void startWater() {
  digitalWrite(solenoidPin, HIGH);
  valveStartedAt = millis();
  valveActive = true;
  valveGapActive = false;
}

void serviceWater(unsigned long nowMs) {
  if (valveActive && nowMs - valveStartedAt >= solenoidMs) {
    digitalWrite(solenoidPin, LOW);
    valveActive = false;
    valveClosedAt = nowMs;
    valveGapActive = true;
  }
}

void printTrialResult(bool completed, bool water, unsigned long nowMs) {
  if (taskMode == WINDOW)
    Serial.print(completed ? F("WINDOW_END,") : F("WINDOW_ABORT,"));
  else if (taskMode == RI)
    Serial.print(completed ? F("RI_END,") : F("RI_ABORT,"));
  else if (taskMode == CRF)
    Serial.print(completed ? F("CRF_END,") : F("CRF_ABORT,"));
  else
    Serial.print(completed ? F("TRIAL_END,") : F("TRIAL_ABORT,"));
  Serial.print(trialNumber);
  Serial.print(','); Serial.print(trialLever1 + trialLever2);
  Serial.print(','); Serial.print(trialActivePresses > 0 ? 1 : 0);
  Serial.print(','); Serial.print(water ? 1 : 0);
  Serial.print(','); Serial.print(trialLever1);
  Serial.print(','); Serial.print(trialLever2);
  Serial.print(','); Serial.print(trialActivePresses);
  Serial.print(','); Serial.print(trialStartedAt);
  Serial.print(','); Serial.print(nowMs);
  if (taskMode == WINDOW) {
    Serial.print(','); Serial.print(windowStartOffsetMs);
    Serial.print(','); Serial.print(windowEndOffsetMs);
    Serial.print(','); Serial.print(earlyL1);
    Serial.print(','); Serial.print(earlyL2);
    Serial.print(','); Serial.print(windowL1);
    Serial.print(','); Serial.print(windowL2);
    Serial.print(','); Serial.print(lateL1);
    Serial.print(','); Serial.print(lateL2);
  } else if (taskMode == RI) {
    Serial.print(','); Serial.print(riArmOffsetMs);
    Serial.print(','); Serial.print(riHarvestOffsetMs);
    Serial.print(','); Serial.print(preArmL1);
    Serial.print(','); Serial.print(preArmL2);
    Serial.print(','); Serial.print(postArmL1);
    Serial.print(','); Serial.print(postArmL2);
  }
  Serial.println();
}

void finishStopIfReady() {
  if (stopPending && !valveActive && queueCount == 0) {
    stopPending = false;
    Serial.println(F("ACK_STOP"));
  }
}

void requestStopWithReason(const char *omissionReason) {
  closePriming();
  bool viWasActive = sessionActive && taskMode == VI;
  sessionActive = false;
  noTone(buzzerPin);
  if (viWasActive) {
    // An earned reward whose valve has not opened is cancelled, not delivered
    // after STOP. A pulse that already started finishes before ACK_STOP.
    unsigned long stopMs = millis();
    byte cancelled = viPendingCount;
    while (viPendingCount > 0) {
      ViReward &reward = viPending[viPendingHead];
      Serial.print(F("VI_REWARD_CANCELLED,")); Serial.print(reward.pressNumber);
      Serial.print(','); Serial.print(reward.cycle);
      Serial.print(','); Serial.println(reward.pressMs);
      viPendingHead = (viPendingHead + 1) % viRewardCapacity;
      viPendingCount--;
    }
    Serial.print(F("VI_END,")); Serial.print(viCycle);
    Serial.print(','); Serial.print(stopMs);
    Serial.print(','); Serial.print(viPressCount);
    Serial.print(','); Serial.print(viRewardsEarned);
    Serial.print(','); Serial.print(viValveOpens);
    Serial.print(','); Serial.println(cancelled);
  }
  if (trialState == TRIAL_RUNNING) {
    if (taskMode == OMISSION) {
      Serial.print(F("INTERVAL_END,"));
      Serial.print(trialNumber);
      Serial.print(F(",ABORT,"));
      Serial.println(trialLever1 + trialLever2);
    } else if (batchLogging) {
      freezeBatch(false, false, millis());
    } else {
      printTrialResult(false, false, millis());
    }
  }
  batchReadPending = false; batchReadTarget = 0; // STOP supersedes a pending pull.
  trialState = NO_TRIAL;
  continueRequested = false;
  if (omissionReason != nullptr) {
    Serial.print(F("OMISSION_STOP,")); Serial.println(omissionReason);
  }
  stopPending = true;
  finishStopIfReady();
}

void requestStop() {
  requestStopWithReason(nullptr);
}

void serviceOmissionLimits(unsigned long nowMs) {
  if (!sessionActive || taskMode != OMISSION) return;
  if (omissionRewardLimit != 0 && omissionRewards >= omissionRewardLimit) {
    requestStopWithReason("REWARD_LIMIT");
  } else if (omissionSessionDurationMs != 0 &&
             (uint32_t)(nowMs - omissionSessionStartedAt) >= omissionSessionDurationMs) {
    requestStopWithReason("TIME_LIMIT");
  }
}

// REACHER operant_VI: windowStart = now + random(0, interval), windowEnd =
// now + interval. random(0, n) is uniform on the integers 0..n-1.
void beginViCycle(unsigned long nowMs) {
  viCycle++;
  viCycleStartedAt = nowMs;
  viAvailableOffsetMs = drawWindowValue(0, viIntervalMs - 1UL);
  viRewardTaken = false;
  Serial.print(F("VI_CYCLE,")); Serial.print(viCycle);
  Serial.print(','); Serial.print(viCycleStartedAt);
  Serial.print(','); Serial.println(viAvailableOffsetMs);
}

void serviceVi(unsigned long nowMs) {
  // Roll the cycle BEFORE presses at or past its end are classified.
  if (nowMs - viCycleStartedAt >= viIntervalMs) beginViCycle(nowMs);
  if (viTimeoutActive && nowMs - viTimeoutStartedAt > viTimeoutMs) viTimeoutActive = false;
  if (viPendingCount == 0 || valveActive) return;
  if (valveGapActive && nowMs - valveClosedAt < valveClosedGapMs) return;
  ViReward &reward = viPending[viPendingHead];
  if (nowMs - reward.pressMs < viRewardDelayMs) return;
  startWater();
  viValveOpens++;
  Serial.print(F("VI_REWARD,")); Serial.print(viValveOpens);
  Serial.print(','); Serial.print(reward.pressNumber);
  Serial.print(','); Serial.print(reward.cycle);
  Serial.print(','); Serial.print(reward.pressMs);
  Serial.print(','); Serial.println(valveStartedAt);
  viPendingHead = (viPendingHead + 1) % viRewardCapacity;
  viPendingCount--;
}

void handleViPress(byte id, unsigned long nowMs) {
  if (nowMs - viCycleStartedAt >= viIntervalMs) beginViCycle(nowMs);
  ViPressClass pressClass;
  if (!isActiveLever(id)) pressClass = VI_UNSELECTED;
  else if (viTimeoutActive && nowMs - viTimeoutStartedAt <= viTimeoutMs) pressClass = VI_TIMEOUT;
  else if (viRewardTaken) pressClass = VI_LATE;
  else if (nowMs - viCycleStartedAt < viAvailableOffsetMs) pressClass = VI_EARLY;
  else pressClass = VI_REWARDED;
  if (pressClass == VI_REWARDED && viPendingCount >= viRewardCapacity) {
    Serial.println(F("ERROR,VI_REWARD_QUEUE_FULL,SESSION_STOPPED"));
    requestStop();
    return;
  }
  viPressCount++;
  if (pressClass == VI_REWARDED) {
    // Tone first: cue onset is the event tied to the press.
    if (viToneMs > 0) tone(buzzerPin, (unsigned int)viToneHz, viToneMs);
    viRewardTaken = true;
    viRewardsEarned++;
    ViReward &reward = viPending[(viPendingHead + viPendingCount) % viRewardCapacity];
    reward.pressNumber = viPressCount;
    reward.cycle = viCycle;
    reward.pressMs = nowMs;
    viPendingCount++;
    if (viTimeoutMs > 0) {
      viTimeoutActive = true;
      viTimeoutStartedAt = nowMs;
    }
  }
  Serial.print(F("VI_PRESS,")); Serial.print(viPressCount);
  Serial.print(','); Serial.print(id);
  Serial.print(',');
  Serial.print(pressClass == VI_REWARDED ? F("REWARD") :
               pressClass == VI_EARLY ? F("EARLY") :
               pressClass == VI_LATE ? F("LATE") :
               pressClass == VI_TIMEOUT ? F("TIMEOUT") : F("UNSELECTED"));
  Serial.print(','); Serial.print(viCycle);
  Serial.print(','); Serial.println(nowMs);
}

void beginTrial(unsigned long nowMs) {
  trialNumber++;
  trialLever1 = trialLever2 = trialActivePresses = 0;
  earlyL1 = earlyL2 = windowL1 = windowL2 = lateL1 = lateL2 = 0;
  preArmL1 = preArmL2 = postArmL1 = postArmL2 = 0;
  if (taskMode == WINDOW) {
    windowStartOffsetMs = drawWindowValue(windowStartMinMs, windowStartMaxMs);
    windowEndOffsetMs = windowStartOffsetMs +
        drawWindowValue(windowLengthMinMs, windowLengthMaxMs);
  } else if (taskMode == RI) {
    riArmOffsetMs = drawExponentialMs(riMeanIntervalMs, trialWindowMs);
    riHarvestOffsetMs = 0;
    riHarvested = false;
  } else if (taskMode == CRF) {
    riHarvested = false;
  }
  if (batchLogging && batchTask()) {
    batchPressCount = 0; batchDropped = 0;
    batchSnapshot.valid = false; batchSnapshot.acknowledged = false;
    batchDeferredError = nullptr; // A pull requested in the preceding gap survives.
  }
  trialStartedAt = nowMs;
  trialState = TRIAL_RUNNING;
  continueRequested = false;
  unsigned long cueMs = taskMode == OMISSION ? omissionBuzzerMs : buzzerMs;
  unsigned long cueHz = taskMode == OMISSION ? omissionBuzzerHz : buzzerHz;
  if (cueMs > 0) tone(buzzerPin, (unsigned int)cueHz, cueMs);
  if (batchLogging && batchTask()) return;
  if (taskMode == OMISSION) Serial.print(F("INTERVAL_START,"));
  else if (taskMode == RI) Serial.print(F("RI_START,"));
  else if (taskMode == CRF) Serial.print(F("CRF_START,"));
  else Serial.print(taskMode == WINDOW ? F("WINDOW_START,") : F("TRIAL_START,"));
  Serial.print(trialNumber);
  Serial.print(','); Serial.print(trialStartedAt);
  if (taskMode == WINDOW) {
    Serial.print(','); Serial.print(windowStartOffsetMs);
    Serial.print(','); Serial.print(windowEndOffsetMs);
  } else if (taskMode == RI) {
    Serial.print(','); Serial.print(riArmOffsetMs);
  }
  Serial.println();
}

void serviceTrial(unsigned long nowMs) {
  if (!sessionActive || taskMode == IMMEDIATE) return;
  if (taskMode == VI) {
    serviceVi(nowMs);
    return;
  }
  if (taskMode == OMISSION) {
    if (trialState == TRIAL_RUNNING &&
        nowMs - trialStartedAt >= omissionIntervalMs) {
      noTone(buzzerPin);
      startWater();
      if (omissionRewards < UINT32_MAX) omissionRewards++;
      trialState = WAIT_REWARD;
      Serial.print(F("REWARD,"));
      Serial.println(trialNumber);
      Serial.print(F("INTERVAL_END,"));
      Serial.print(trialNumber);
      Serial.print(F(",REWARD,"));
      Serial.println(trialLever1 + trialLever2);
      if (omissionRewardLimit != 0 && omissionRewards >= omissionRewardLimit) {
        requestStopWithReason("REWARD_LIMIT");
        return;
      }
    }
    if (trialState == WAIT_REWARD && !valveActive) {
      trialGapStartedAt = nowMs;
      trialState = OMISSION_REWARD_GAP;
    }
    if (trialState == OMISSION_REWARD_GAP &&
        nowMs - trialGapStartedAt >= omissionRewardPauseMs) {
      beginTrial(nowMs);
    }
    if (trialState == OMISSION_RESET_GAP &&
        nowMs - trialGapStartedAt >= omissionResetDelayMs) {
      beginTrial(nowMs);
    }
    return;
  }
  if (taskMode != CRF && trialState == TRIAL_RUNNING && nowMs - trialStartedAt >= trialWindowMs) {
    noTone(buzzerPin);
    // RI trials normally end at the harvesting press; reaching the cap never pays.
    bool water = taskMode != RI && trialActivePresses > 0;
    if (water) startWater();
    trialState = WAIT_REWARD;
    if (batchLogging) freezeBatch(true, water, nowMs);
    else printTrialResult(true, water, nowMs);
  }
  if (trialState == WAIT_REWARD && !valveActive) {
    trialGapStartedAt = nowMs;
    trialState = TRIAL_GAP;
  }
  if (trialState == TRIAL_GAP && continueRequested &&
      nowMs - trialGapStartedAt >= trialPauseMs) {
    beginTrial(nowMs);
  }
}

void handlePress(byte id, unsigned long nowMs) {
  if (!sessionActive) return;
  if (taskMode == VI) {
    handleViPress(id, nowMs);
    return;
  }
  if (taskMode == RI || taskMode == CRF) {
    if (trialState != TRIAL_RUNNING) return;
    if (id == 1) trialLever1++; else trialLever2++;
    unsigned long elapsed = nowMs - trialStartedAt;
    bool scheduleArmed = taskMode == CRF || elapsed >= riArmOffsetMs;
    if (taskMode == RI) {
      if (scheduleArmed) { if (id == 1) postArmL1++; else postArmL2++; }
      else { if (id == 1) preArmL1++; else preArmL2++; }
    }
    captureBatchPress(id, nowMs);
    if (trialState != TRIAL_RUNNING) return; // Press-buffer overflow aborted the trial.
    if (scheduleArmed && isActiveLever(id) && !riHarvested) {
      riHarvested = true;
      riHarvestOffsetMs = elapsed;
      trialActivePresses++;
      if (taskMode == RI) noTone(buzzerPin);
      startWater();                 // deliver AT the harvesting press; CRF cue keeps its duration
      trialState = WAIT_REWARD;
      if (batchLogging) freezeBatch(true, true, nowMs);
      else printTrialResult(true, true, nowMs);
    }
    return;
  }
  if (taskMode == TRIAL || taskMode == WINDOW || taskMode == OMISSION) {
    if (trialState != TRIAL_RUNNING) return;
    if (id == 1) trialLever1++; else trialLever2++;
    if (taskMode == OMISSION) {
      if (omissionPressEvents) {
        Serial.print(F("OMISSION_PRESS,")); Serial.print(trialNumber);
        Serial.print(','); Serial.print(id);
        Serial.print(','); Serial.println(nowMs);
      }
      if (!isActiveLever(id)) return;
      trialActivePresses++;
      noTone(buzzerPin);
      Serial.print(F("LEVER_PRESS,"));
      Serial.print(trialNumber);
      Serial.print(','); Serial.print(id);
      Serial.print(','); Serial.println(nowMs);
      Serial.print(F("INTERVAL_RESET,"));
      Serial.println(trialNumber);
      Serial.print(F("INTERVAL_END,"));
      Serial.print(trialNumber);
      Serial.print(F(",RESET,"));
      Serial.println(trialLever1 + trialLever2);
      trialGapStartedAt = nowMs;
      trialState = OMISSION_RESET_GAP;
      return;
    }
    bool inWindow = true;
    if (taskMode == WINDOW) {
      unsigned long elapsed = nowMs - trialStartedAt;
      inWindow = elapsed >= windowStartOffsetMs && elapsed < windowEndOffsetMs;
      if (elapsed < windowStartOffsetMs) {
        if (id == 1) earlyL1++; else earlyL2++;
      } else if (inWindow) {
        if (id == 1) windowL1++; else windowL2++;
      } else {
        if (id == 1) lateL1++; else lateL2++;
      }
    }
    if (isActiveLever(id) && inWindow) trialActivePresses++;
    captureBatchPress(id, nowMs);
    return;
  }
  if (queueCount >= queueCapacity) {
    Serial.println(F("ERROR,PRESS_QUEUE_FULL,SESSION_STOPPED"));
    requestStop();
    return;
  }
  PressEvent &event = pressQueue[queueTail];
  event.number = ++pressNumber;
  event.detectedAt = nowMs;
  event.leverId = id;
  event.eligible = isActiveLever(id);
  queueTail = (queueTail + 1) % queueCapacity;
  queueCount++;
}

void updateLever(Lever &lever, unsigned long nowMs) {
  bool noClosed = digitalRead(lever.noPin) == LOW;
  bool ncClosed = digitalRead(lever.ncPin) == LOW;
  LeverState raw = noClosed && !ncClosed ? PRESSED :
                   (!noClosed && ncClosed ? RELEASED : INVALID);
  if (raw != lever.raw) {
    lever.raw = raw;
    lever.changedAt = nowMs;
  }
  if (nowMs - lever.changedAt < debounceMs) return;
  if (raw == RELEASED) {
    lever.armed = true;
  } else if (raw == PRESSED && lever.armed) {
    lever.armed = false;
    handlePress(lever.id, nowMs);
  }
}

void servicePressQueue(unsigned long nowMs) {
  if (queueCount == 0) return;
  PressEvent event = pressQueue[queueHead];
  bool water = sessionActive && taskMode == IMMEDIATE && event.eligible;
  if (stopPending && valveActive) return;
  if (water && (valveActive ||
      (valveGapActive && nowMs - valveClosedAt < valveClosedGapMs))) return;
  queueHead = (queueHead + 1) % queueCapacity;
  queueCount--;
  if (water) startWater();
  Serial.print(F("PRESS,")); Serial.print(event.number);
  Serial.print(','); Serial.print(event.leverId);
  Serial.print(','); Serial.print(water ? 1 : 0);
  Serial.print(','); Serial.println(event.detectedAt);
}

bool parseTrialSettings(const char *text, unsigned long values[4]) {
  for (byte i = 0; i < 4; i++) {
    if (*text < '0' || *text > '9') return false;
    unsigned long n = 0;
    while (*text >= '0' && *text <= '9') {
      n = n * 10UL + (*text++ - '0');
      if (n > 3600000UL) return false;
    }
    values[i] = n;
    if (i < 3) { if (*text++ != ',') return false; }
    else if (*text != '\0') return false;
  }
  return values[0] >= 1 && values[2] <= values[0] &&
         values[3] >= 31 && values[3] <= 20000;
}

bool parseCrfSettings(const char *text, unsigned long values[3]) {
  for (byte i = 0; i < 3; i++) {
    if (*text < '0' || *text > '9') return false;
    unsigned long n = 0;
    while (*text >= '0' && *text <= '9') {
      unsigned long digit = *text++ - '0';
      if (n > (3600000UL - digit) / 10UL) return false;
      n = n * 10UL + digit;
    }
    values[i] = n;
    if (i < 2) { if (*text++ != ',') return false; }
    else if (*text != '\0') return false;
  }
  return values[2] >= 31 && values[2] <= 20000;
}

bool parseWindowSettings(const char *text, unsigned long values[5]) {
  const unsigned long maxValue = 2147483646UL;
  for (byte i = 0; i < 5; i++) {
    if (*text < '0' || *text > '9') return false;
    unsigned long n = 0;
    while (*text >= '0' && *text <= '9') {
      unsigned long digit = *text++ - '0';
      if (n > (maxValue - digit) / 10UL) return false;
      n = n * 10UL + digit;
    }
    values[i] = n;
    if (i < 4) { if (*text++ != ',') return false; }
    else if (*text != '\0') return false;
  }
  return values[0] <= values[1] && values[2] >= 1 &&
         values[2] <= values[3] && values[1] <= trialWindowMs &&
         values[3] <= trialWindowMs - values[1] && values[4] >= 1;
}

bool parseOmissionSettings(const char *text, unsigned long values[5]) {
  for (byte i = 0; i < 5; i++) {
    if (*text < '0' || *text > '9') return false;
    unsigned long n = 0;
    while (*text >= '0' && *text <= '9') {
      unsigned long digit = *text++ - '0';
      if (n > (3600000UL - digit) / 10UL) return false;
      n = n * 10UL + digit;
    }
    values[i] = n;
    if (i < 4) { if (*text++ != ',') return false; }
    else if (*text != '\0') return false;
  }
  return values[0] >= 1 && values[1] <= 3600000UL &&
         values[2] <= 3600000UL && values[3] <= values[0] &&
         values[4] >= 31 && values[4] <= 20000;
}

bool parseRiSettings(const char *text, unsigned long values[2]) {
  const unsigned long maxValue = 2147483646UL;
  for (byte i = 0; i < 2; i++) {
    if (*text < '0' || *text > '9') return false;
    unsigned long n = 0;
    while (*text >= '0' && *text <= '9') {
      unsigned long digit = *text++ - '0';
      if (n > (maxValue - digit) / 10UL) return false;
      n = n * 10UL + digit;
    }
    values[i] = n;
    if (i < 1) { if (*text++ != ',') return false; }
    else if (*text != '\0') return false;
  }
  return values[0] >= 100 && values[0] <= trialWindowMs && values[1] >= 1;
}

bool parseViSettings(const char *text, unsigned long values[6]) {
  const unsigned long maxValue = 2147483646UL;
  for (byte i = 0; i < 6; i++) {
    if (*text < '0' || *text > '9') return false;
    unsigned long n = 0;
    while (*text >= '0' && *text <= '9') {
      unsigned long digit = *text++ - '0';
      if (n > (maxValue - digit) / 10UL) return false;
      n = n * 10UL + digit;
    }
    values[i] = n;
    if (i < 5) { if (*text++ != ',') return false; }
    else if (*text != '\0') return false;
  }
  return values[0] >= 1000 && values[0] <= 3600000UL &&
         values[1] <= values[0] &&
         values[2] >= 31 && values[2] <= 20000 &&
         values[3] <= values[0] && values[4] <= 3600000UL &&
         values[5] >= 1;
}

bool parseBatchQuery(const char *text, uint32_t values[2], byte fields) {
  const uint32_t maxValue = UINT32_MAX;
  for (byte i = 0; i < fields; i++) {
    if (*text < '0' || *text > '9') return false;
    uint32_t n = 0;
    while (*text >= '0' && *text <= '9') {
      uint32_t digit = (uint32_t)(*text++ - '0');
      if (n > (maxValue - digit) / 10U) return false;
      n = n * 10U + digit;
    }
    values[i] = n;
    if (i + 1 < fields) { if (*text++ != ',') return false; }
    else if (*text != '\0') return false;
  }
  return values[0] >= 1;
}

bool parseOmissionLimits(const char *text, uint32_t values[2]) {
  for (byte i = 0; i < 2; i++) {
    if (*text < '0' || *text > '9') return false;
    uint32_t n = 0;
    while (*text >= '0' && *text <= '9') {
      uint32_t digit = (uint32_t)(*text++ - '0');
      if (n > (UINT32_MAX - digit) / 10U) return false;
      n = n * 10U + digit;
    }
    values[i] = n;
    if (i == 0) { if (*text++ != ',') return false; }
    else if (*text != '\0') return false;
  }
  return values[1] <= INT32_MAX;
}

bool batchQuery(const char *text, uint32_t values[2], byte fields) {
  if (!parseBatchQuery(text, values, fields)) {
    Serial.println(F("ERROR,INVALID_BATCH_QUERY")); return false;
  }
  if (!batchSnapshot.valid || values[0] != batchSnapshot.trial) {
    Serial.println(F("ERROR,BATCH_NOT_FOUND")); return false;
  }
  return true;
}

void handleCommand() {
  commandBuffer[commandLength] = '\0';
  if (batchCritical()) {
    if (strcmp(commandBuffer, "STOP") == 0) requestStop();
    else if (strcmp(commandBuffer, "GET_BATCH") == 0) {
      batchReadPending = true; batchReadTarget = (uint32_t)trialNumber;
    }
    else if (commandLength > 0) batchDeferredError = "BATCH_BUSY";
    return; // Never send any command response while timing hardware.
  }
  if (strcmp(commandBuffer, "STOP") == 0) {
    requestStop(); return;
  }
  if (strcmp(commandBuffer, "GET_CAPABILITIES") == 0 ||
      strcmp(commandBuffer, "GET_LEVERS") == 0 ||
      strncmp(commandBuffer, "SET_PRIME,", 10) == 0) {
    if (sessionActive || stopPending || valveActive || queueCount != 0) {
      Serial.println(F("ERROR,HARDWARE_BUSY")); return;
    }
    if (strcmp(commandBuffer, "GET_CAPABILITIES") == 0) {
      Serial.print(F("CAPABILITIES,GUI1,")); Serial.println(solenoidMs);
    } else if (strcmp(commandBuffer, "GET_LEVERS") == 0) {
      printLevers();
    } else if (strcmp(commandBuffer, "SET_PRIME,OFF") == 0) {
      closePriming(); Serial.println(F("ACK_PRIME,OFF"));
    } else if (strcmp(commandBuffer, "SET_PRIME,ON") == 0) {
      if (batchSnapshot.valid && !batchSnapshot.acknowledged) {
        Serial.println(F("ERROR,DATA_PENDING")); return;
      }
      // Finish the first reply before opening the valve: a driver failure
      // during that ACK must leave a previously closed valve closed. Renewed
      // holds and the watchdog still require normal loop/driver progress.
      Serial.println(F("ACK_PRIME,ON"));
      primeActive = true; primeRenewedAt = millis();
      digitalWrite(solenoidPin, HIGH);
    } else Serial.println(F("ERROR,INVALID_PRIME"));
    return;
  }
  if (strcmp(commandBuffer, "GET_BATCH") == 0) {
    if (batchLogging && sessionActive && continueRequested) {
      // ACK_CONTINUE precedes the configured pause. This pull is for the
      // upcoming trial, not the acknowledged snapshot still held in RAM.
      batchReadPending = true; batchReadTarget = (uint32_t)(trialNumber + 1UL);
    } else printBatchReady();
    return;
  }
  uint32_t queryValues[2] = {};
  if (strncmp(commandBuffer, "GET_META,", 9) == 0) {
    if (!batchQuery(commandBuffer + 9, queryValues, 1)) return;
    Serial.print(F("META,")); Serial.print(batchSnapshot.trial);
    Serial.print(','); Serial.print(batchSnapshot.startMs);
    Serial.print(','); Serial.println(batchSnapshot.endMs);
    return;
  }
  if (strncmp(commandBuffer, "GET_COUNTS,", 11) == 0) {
    if (!batchQuery(commandBuffer + 11, queryValues, 1)) return;
    Serial.print(F("COUNTS,")); Serial.print(batchSnapshot.trial);
    Serial.print(','); Serial.print(batchSnapshot.lever1);
    Serial.print(','); Serial.print(batchSnapshot.lever2);
    Serial.print(','); Serial.println(batchSnapshot.active);
    return;
  }
  if (strncmp(commandBuffer, "GET_WINDOW,", 11) == 0) {
    if (!batchQuery(commandBuffer + 11, queryValues, 1)) return;
    Serial.print(F("WINDOW,")); Serial.print(batchSnapshot.trial);
    Serial.print(','); Serial.print(batchSnapshot.windowStart);
    Serial.print(','); Serial.println(batchSnapshot.windowEnd);
    return;
  }
  if (strncmp(commandBuffer, "GET_CONTEXT,", 12) == 0) {
    if (!batchQuery(commandBuffer + 12, queryValues, 1)) return;
    Serial.print(F("CONTEXT,")); Serial.print(batchSnapshot.trial);
    Serial.print(',');
    Serial.print(batchSnapshot.mode == WINDOW ? F("WINDOW") :
                 (batchSnapshot.mode == RI ? F("RI") :
                 (batchSnapshot.mode == CRF ? F("CRF") : F("TRIAL"))));
    Serial.print(','); Serial.print(activeName(batchSnapshot.selected));
    Serial.print(','); Serial.println(solenoidMs);
    return;
  }
  if (strncmp(commandBuffer, "GET_PRESS,", 10) == 0) {
    if (!batchQuery(commandBuffer + 10, queryValues, 2)) return;
    uint32_t index = queryValues[1];
    if (index < 1 || index > batchPressCount) {
      Serial.println(F("ERROR,PRESS_INDEX_RANGE")); return;
    }
    Serial.print(F("PRESS_DATA,")); Serial.print(batchSnapshot.trial);
    Serial.print(','); Serial.print(index);
    uint16_t end = (uint16_t)index + 3;
    if (end > batchPressCount) end = batchPressCount;
    for (uint16_t entry = (uint16_t)index; entry <= end; entry++) {
      Serial.print(','); Serial.print(batchPressWords[entry - 1]);
    }
    Serial.println();
    return;
  }
  if (strncmp(commandBuffer, "ACK_BATCH,", 10) == 0) {
    if (!batchQuery(commandBuffer + 10, queryValues, 1)) return;
    batchSnapshot.acknowledged = true;
    Serial.print(F("ACK_BATCH,")); Serial.println(batchSnapshot.trial);
    return;
  }
  if (strncmp(commandBuffer, "SET_", 4) == 0 && (sessionActive || stopPending)) {
    Serial.println(F("ERROR,STOP_BEFORE_CONFIGURING"));
    return;
  }
  if (strncmp(commandBuffer, "SET_", 4) == 0 &&
      batchSnapshot.valid && !batchSnapshot.acknowledged) {
    Serial.println(F("ERROR,DATA_PENDING")); return;
  }
  if (strncmp(commandBuffer, "SET_PRESS_LOG,", 14) == 0) {
    const char *value = commandBuffer + 14;
    if (strcmp(value, "BATCH") == 0) {
      if (!batchTask()) {
        Serial.println(F("ERROR,BATCH_REQUIRES_TRIAL")); return;
      }
      batchLogging = true; omissionPressEvents = false;
      Serial.print(F("ACK_PRESS_LOG,BATCH,")); Serial.print(batchCapacity);
      Serial.print(','); Serial.println(solenoidMs);
    } else if (strcmp(value, "EVENTS") == 0) {
      if (taskMode != OMISSION) {
        Serial.println(F("ERROR,EVENTS_REQUIRES_OMISSION")); return;
      }
      omissionPressEvents = true; batchLogging = false;
      Serial.println(F("ACK_PRESS_LOG,EVENTS"));
    } else if (strcmp(value, "OFF") == 0) {
      batchLogging = false; omissionPressEvents = false;
      Serial.println(F("ACK_PRESS_LOG,OFF"));
    } else Serial.println(F("ERROR,USE_BATCH_MODE"));
  } else if (strncmp(commandBuffer, "SET_TASK,", 9) == 0) {
    const char *value = commandBuffer + 9;
    if (strcmp(value, "IMMEDIATE") == 0) taskMode = IMMEDIATE;
    else if (strcmp(value, "TRIAL") == 0) taskMode = TRIAL;
    else if (strcmp(value, "WINDOW") == 0) taskMode = WINDOW;
    else if (strcmp(value, "OMISSION") == 0) taskMode = OMISSION;
    else if (strcmp(value, "VI") == 0) taskMode = VI;
    else if (strcmp(value, "RI") == 0) taskMode = RI;
    else if (strcmp(value, "CRF") == 0) taskMode = CRF;
    else { Serial.println(F("ERROR,INVALID_TASK")); return; }
    batchLogging = false; omissionPressEvents = false; // Optional logs require explicit opt-in.
    omissionRewardLimit = omissionSessionDurationMs = 0; // Optional limits require explicit opt-in.
    crfConfigured = false;
    Serial.print(F("ACK_TASK,")); Serial.println(value);
  } else if (strncmp(commandBuffer, "SET_ACTIVE,", 11) == 0) {
    const char *value = commandBuffer + 11;
    if (strcmp(value, "BOTH") == 0) activeLever = 0;
    else if (strcmp(value, "LEVER1") == 0) activeLever = 1;
    else if (strcmp(value, "LEVER2") == 0) activeLever = 2;
    else { Serial.println(F("ERROR,INVALID_ACTIVE_MODE")); return; }
    Serial.print(F("ACK_ACTIVE,")); Serial.println(value);
  } else if (strncmp(commandBuffer, "SET_TRIAL,", 10) == 0) {
    unsigned long values[4];
    if (!parseTrialSettings(commandBuffer + 10, values)) {
      Serial.println(F("ERROR,INVALID_TRIAL_SETTINGS")); return;
    }
    trialWindowMs = values[0]; trialPauseMs = values[1];
    windowConfigured = false; // Revalidate window bounds after any duration change.
    riConfigured = false;     // The RI mean is bounded by the trial cap.
    crfConfigured = false;    // Shared pause/cue edits require explicit CRF configuration.
    buzzerMs = values[2]; buzzerHz = values[3];
    Serial.print(F("ACK_TRIAL,"));
    for (byte i = 0; i < 4; i++) {
      Serial.print(values[i]);
      if (i < 3) Serial.print(','); else Serial.println();
    }
  } else if (strncmp(commandBuffer, "SET_CRF,", 8) == 0) {
    unsigned long values[3];
    if (!parseCrfSettings(commandBuffer + 8, values)) {
      Serial.println(F("ERROR,INVALID_CRF_SETTINGS")); return;
    }
    trialPauseMs = values[0]; buzzerMs = values[1]; buzzerHz = values[2];
    crfConfigured = true;
    Serial.print(F("ACK_CRF,"));
    for (byte i = 0; i < 3; i++) {
      Serial.print(values[i]);
      if (i < 2) Serial.print(','); else Serial.println();
    }
  } else if (strncmp(commandBuffer, "SET_WINDOW,", 11) == 0) {
    unsigned long values[5];
    if (!parseWindowSettings(commandBuffer + 11, values)) {
      Serial.println(F("ERROR,INVALID_WINDOW_SETTINGS")); return;
    }
    windowStartMinMs = values[0]; windowStartMaxMs = values[1];
    windowLengthMinMs = values[2]; windowLengthMaxMs = values[3];
    windowSeed = values[4];
    windowConfigured = true;
    Serial.print(F("ACK_WINDOW,"));
    for (byte i = 0; i < 5; i++) {
      Serial.print(values[i]);
      if (i < 4) Serial.print(','); else Serial.println();
    }
  } else if (strncmp(commandBuffer, "SET_OMISSION_LIMITS,", 20) == 0) {
    uint32_t values[2];
    if (!parseOmissionLimits(commandBuffer + 20, values)) {
      Serial.println(F("ERROR,INVALID_OMISSION_LIMITS")); return;
    }
    omissionRewardLimit = values[0]; omissionSessionDurationMs = values[1];
    Serial.print(F("ACK_OMISSION_LIMITS,")); Serial.print(omissionRewardLimit);
    Serial.print(','); Serial.println(omissionSessionDurationMs);
  } else if (strncmp(commandBuffer, "SET_OMISSION,", 13) == 0) {
    unsigned long values[5];
    if (!parseOmissionSettings(commandBuffer + 13, values)) {
      Serial.println(F("ERROR,INVALID_OMISSION_SETTINGS")); return;
    }
    omissionIntervalMs = values[0];
    omissionResetDelayMs = values[1];
    omissionRewardPauseMs = values[2];
    omissionBuzzerMs = values[3];
    omissionBuzzerHz = values[4];
    omissionConfigured = true;
    Serial.print(F("ACK_OMISSION,"));
    for (byte i = 0; i < 5; i++) {
      Serial.print(values[i]);
      if (i < 4) Serial.print(','); else Serial.println();
    }
  } else if (strncmp(commandBuffer, "SET_RI,", 7) == 0) {
    unsigned long values[2];
    if (!parseRiSettings(commandBuffer + 7, values)) {
      Serial.println(F("ERROR,INVALID_RI_SETTINGS")); return;
    }
    riMeanIntervalMs = values[0];
    riSeed = values[1];
    riConfigured = true;
    Serial.print(F("ACK_RI,"));
    Serial.print(values[0]); Serial.print(',');
    Serial.println(values[1]);
  } else if (strncmp(commandBuffer, "SET_VI,", 7) == 0) {
    unsigned long values[6];
    if (!parseViSettings(commandBuffer + 7, values)) {
      Serial.println(F("ERROR,INVALID_VI_SETTINGS")); return;
    }
    viIntervalMs = values[0]; viToneMs = values[1]; viToneHz = values[2];
    viRewardDelayMs = values[3]; viTimeoutMs = values[4]; viSeed = values[5];
    viConfigured = true;
    Serial.print(F("ACK_VI,"));
    for (byte i = 0; i < 6; i++) {
      Serial.print(values[i]);
      if (i < 5) Serial.print(','); else Serial.println();
    }
  } else if (strcmp(commandBuffer, "START") == 0) {
    if (primeActive) { Serial.println(F("ERROR,PRIME_ACTIVE")); return; }
    if (batchSnapshot.valid && !batchSnapshot.acknowledged) {
      Serial.println(F("ERROR,DATA_PENDING")); return;
    }
    if (stopPending) { Serial.println(F("ERROR,STOP_IN_PROGRESS")); return; }
    if (taskMode == WINDOW && !windowConfigured) {
      Serial.println(F("ERROR,CONFIGURE_WINDOW_BEFORE_START")); return;
    }
    if (taskMode == OMISSION && !omissionConfigured) {
      Serial.println(F("ERROR,CONFIGURE_OMISSION_BEFORE_START")); return;
    }
    if (taskMode == VI && !viConfigured) {
      Serial.println(F("ERROR,CONFIGURE_VI_BEFORE_START")); return;
    }
    if (taskMode == RI && !riConfigured) {
      Serial.println(F("ERROR,CONFIGURE_RI_BEFORE_START")); return;
    }
    if (taskMode == CRF && !crfConfigured) {
      Serial.println(F("ERROR,CONFIGURE_CRF_BEFORE_START")); return;
    }
    bool newSession = !sessionActive;
    if (newSession) {
      pressNumber = trialNumber = 0;
      omissionRewards = 0;
      omissionSessionStartedAt = (uint32_t)millis();
      windowRngState = (uint32_t)(taskMode == VI ? viSeed :
                                  (taskMode == RI ? riSeed : windowSeed));
      viCycle = viPressCount = viRewardsEarned = viValveOpens = 0;
      viPendingHead = viPendingCount = 0;
      viRewardTaken = viTimeoutActive = false;
      queueHead = queueTail = queueCount = 0;
      lever1.armed = lever2.armed = false;
      trialState = NO_TRIAL;
      continueRequested = false;
      sessionActive = true;
    }
    Serial.println(F("ACK_START"));
    if (newSession && taskMode == VI) beginViCycle(millis());
    else if (newSession && taskMode != IMMEDIATE) beginTrial(millis());
  } else if (strcmp(commandBuffer, "CONTINUE") == 0) {
    if (batchLogging && (!batchSnapshot.valid || !batchSnapshot.acknowledged)) {
      Serial.println(F("ERROR,DATA_PENDING")); return;
    }
    if (sessionActive && batchTask() &&
        (trialState == WAIT_REWARD || trialState == TRIAL_GAP)) {
      continueRequested = true;
      Serial.print(F("ACK_CONTINUE,")); Serial.println(trialNumber);
    } else Serial.println(F("ERROR,CONTINUE_NOT_EXPECTED"));
  } else if (strcmp(commandBuffer, "STOP") == 0) {
    requestStop();
  } else if (commandLength > 0) Serial.println(F("ERROR,UNKNOWN_COMMAND"));
}

void readCommands() {
  byte bytesRead = 0;
  while (Serial.available() > 0 && bytesRead++ < 32) {
    int incoming = Serial.read();
    if (incoming < 0) break; // Some USB cores report bytes before DTR permits read.
    char c = (char)incoming;
    if (c == '\n') {
      if (commandOverflow) {
        if (batchCritical()) batchDeferredError = "COMMAND_TOO_LONG";
        else Serial.println(F("ERROR,COMMAND_TOO_LONG"));
      }
      else handleCommand();
      commandLength = 0; commandOverflow = false;
    } else if (c != '\r') {
      if (commandLength < sizeof(commandBuffer) - 1) commandBuffer[commandLength++] = c;
      else commandOverflow = true;
    }
  }
}

void setup() {
  digitalWrite(solenoidPin, LOW);
  pinMode(solenoidPin, OUTPUT);
  pinMode(buzzerPin, OUTPUT);
  pinMode(lever1.noPin, INPUT_PULLUP); pinMode(lever1.ncPin, INPUT_PULLUP);
  pinMode(lever2.noPin, INPUT_PULLUP); pinMode(lever2.ncPin, INPUT_PULLUP);
  Serial.begin(115200);
  Serial.println(F("READY"));
}

void loop() {
  servicePriming(millis());
  serviceWater(millis());
  readCommands();
  unsigned long nowMs = millis();
  // Session cutoff precedes an interval deadline, so no reward starts at/after it.
  serviceOmissionLimits(nowMs);
  // Close a window BEFORE processing presses at or past its deadline.
  serviceTrial(nowMs);
  updateLever(lever1, nowMs); updateLever(lever2, nowMs);
  serviceWater(millis());
  servicePressQueue(millis());
  finishStopIfReady();
  serviceBatchReplies();
}


