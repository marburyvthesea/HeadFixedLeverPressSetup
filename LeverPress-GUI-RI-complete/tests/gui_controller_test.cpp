#include <cassert>
#include <climits>
#include <iostream>
#include <string>
#include "../leverTaskControllerWindow/leverTaskControllerWindow.ino"

void resetGuiController() {
 taskMode=IMMEDIATE;trialState=NO_TRIAL;activeLever=0;
 sessionActive=stopPending=valveActive=valveGapActive=primeActive=omissionPressEvents=false;
 primeRenewedAt=valveStartedAt=valveClosedAt=0;
 trialWindowMs=1000;trialPauseMs=100;buzzerMs=100;buzzerHz=4000;
 trialNumber=trialStartedAt=trialGapStartedAt=0;
 trialLever1=trialLever2=trialActivePresses=0;continueRequested=false;
 windowStartMinMs=windowStartMaxMs=200;windowLengthMinMs=windowLengthMaxMs=300;
 windowSeed=windowRngState=1;windowStartOffsetMs=windowEndOffsetMs=0;
 earlyL1=earlyL2=windowL1=windowL2=lateL1=lateL2=0;windowConfigured=false;
 omissionIntervalMs=1000;omissionResetDelayMs=omissionRewardPauseMs=100;
 omissionBuzzerMs=100;omissionBuzzerHz=4000;omissionConfigured=false;
 omissionRewardLimit=omissionSessionDurationMs=omissionRewards=omissionSessionStartedAt=0;
 batchLogging=batchReadPending=false;batchReadTarget=0;batchPressCount=0;batchDropped=0;
 batchSnapshot={};batchDeferredError=nullptr;
 queueHead=queueTail=queueCount=0;pressNumber=0;commandLength=0;commandOverflow=false;
 lever1={2,3,1,INVALID,0,false};lever2={9,10,2,INVALID,0,false};
 mockNow=1000;mockToneCount=0;
 std::fill(std::begin(mockPins),std::end(mockPins),LOW);
 std::fill(std::begin(mockRisingEdges),std::end(mockRisingEdges),0);
 mockPins[lever1.noPin]=mockPins[lever2.noPin]=HIGH;
 Serial.output.clear();Serial.input.clear();Serial.writeCalls=0;Serial.readingAllowed=true;
 mockAllowWrite=[](){return !batchCritical();};
}
std::string cmd(const std::string &value) {
 assert(value.size()<sizeof(commandBuffer));
 std::copy(value.begin(),value.end(),commandBuffer);commandLength=static_cast<byte>(value.size());
 auto before=Serial.output.size();handleCommand();commandLength=0;
 return Serial.output.substr(before);
}
void at(unsigned long time) {mockNow=time;loop();}
void hardwareBusy() {
 assert(cmd("GET_LEVERS")=="ERROR,HARDWARE_BUSY\r\n");
 assert(cmd("GET_CAPABILITIES")=="ERROR,HARDWARE_BUSY\r\n");
 assert(cmd("SET_PRIME,ON")=="ERROR,HARDWARE_BUSY\r\n");
 assert(cmd("SET_PRIME,OFF")=="ERROR,HARDWARE_BUSY\r\n");
 assert(!primeActive);
}
void testReadback() {
 resetGuiController();static_assert(solenoidMs==275,"Preserve rig calibration");
 assert(cmd("GET_CAPABILITIES")=="CAPABILITIES,GUI1,275\r\n");
 assert(cmd("GET_LEVERS")=="LEVERS,RELEASED,RELEASED,0,1,0,1,0,275\r\n");
 mockPins[lever2.noPin]=LOW;mockPins[lever2.ncPin]=HIGH;
 assert(cmd("GET_LEVERS")=="LEVERS,RELEASED,PRESSED,0,1,1,0,0,275\r\n");
 mockPins[lever1.noPin]=LOW;mockPins[lever1.ncPin]=LOW;
 mockPins[lever2.noPin]=HIGH;mockPins[lever2.ncPin]=HIGH;
 assert(cmd("GET_LEVERS")=="LEVERS,INVALID,INVALID,1,1,0,0,0,275\r\n");
 assert(pressNumber==0 && queueCount==0 && trialLever1==0 && trialLever2==0);
 assert(!valveActive && mockPins[solenoidPin]==LOW);
 assert(cmd("SET_PRIME,bad")=="ERROR,INVALID_PRIME\r\n");
}
void testPrimingAckOrder() {
 resetGuiController();
 mockAllowWrite=[](){
   // Model two slow ACK writes. The valve must still be closed during both.
   mockNow+=50;
   return !primeActive && mockPins[solenoidPin]==LOW;
 };
 assert(cmd("SET_PRIME,ON")=="ACK_PRIME,ON\r\n");
 assert(primeActive && primeRenewedAt==mockNow && mockNow==1100);
 mockAllowWrite=[](){return !batchCritical();};
 at(3099);assert(primeActive);at(3100);assert(!primeActive);
}
void testPriming() {
 resetGuiController();
 assert(cmd("SET_PRIME,ON")=="ACK_PRIME,ON\r\n");
 assert(primeActive && !valveActive && mockPins[solenoidPin]==HIGH);
 assert(cmd("GET_LEVERS")=="LEVERS,RELEASED,RELEASED,0,1,0,1,1,275\r\n");
 assert(cmd("START")=="ERROR,PRIME_ACTIVE\r\n" && !sessionActive);
 at(2999);assert(primeActive && mockPins[solenoidPin]==HIGH);
 at(3000);assert(!primeActive && mockPins[solenoidPin]==LOW);
 cmd("SET_PRIME,ON");at(4500);cmd("SET_PRIME,ON");
 at(6499);assert(primeActive);at(6500);assert(!primeActive);
 cmd("SET_PRIME,ON");assert(cmd("STOP")=="ACK_STOP\r\n");
 assert(!primeActive && !valveActive && mockPins[solenoidPin]==LOW);
 cmd("SET_PRIME,ON");assert(cmd("SET_PRIME,OFF")=="ACK_PRIME,OFF\r\n");
 assert(!primeActive && mockPins[solenoidPin]==LOW);
 assert(pressNumber==0 && queueCount==0 && trialNumber==0);
 assert(omissionRewards==0); // Manual priming is never an earned reward.
 mockNow=ULONG_MAX-100;cmd("SET_PRIME,ON");
 at(mockNow+1999);assert(primeActive);at(mockNow+1);assert(!primeActive);
}
void testBusyAndPulseIndependence() {
 resetGuiController();cmd("START");hardwareBusy();cmd("STOP");
 stopPending=true;hardwareBusy();stopPending=false;
 queueCount=1;hardwareBusy();queueCount=0;
 startWater();hardwareBusy();assert(valveActive && mockPins[solenoidPin]==HIGH);
 assert(cmd("STOP").empty());
 assert(stopPending && valveActive && mockPins[solenoidPin]==HIGH);
 at(1274);assert(valveActive);at(1275);assert(!valveActive && !stopPending);
 assert(mockPins[solenoidPin]==LOW && Serial.output.find("ACK_STOP\r\n")!=std::string::npos);
}
void configureBatch() {
 cmd("SET_TASK,TRIAL");cmd("SET_ACTIVE,LEVER2");
 cmd("SET_TRIAL,1000,100,100,4000");cmd("SET_PRESS_LOG,BATCH");cmd("START");
}
void testBatchSilenceAndRetention() {
 resetGuiController();configureBatch();auto output=Serial.output;
 for(auto request:{"GET_LEVERS","GET_CAPABILITIES","SET_PRIME,ON","SET_PRIME,OFF","SET_PRESS_LOG,EVENTS","SET_OMISSION_LIMITS,100,2400000"}) {
   assert(cmd(request).empty());assert(Serial.output==output && !primeActive);
 }
 handlePress(2,1100);at(2000);assert(valveActive);
 for(auto request:{"GET_LEVERS","GET_CAPABILITIES","SET_PRIME,ON","SET_PRIME,OFF"}) {
   assert(cmd(request).empty());assert(Serial.output==output && !primeActive);
 }
 at(2274);assert(valveActive && Serial.output==output);
 at(2275);assert(!valveActive && Serial.output.substr(output.size())=="ERROR,BATCH_BUSY\r\n");
 assert(batchSnapshot.valid && !batchSnapshot.acknowledged && batchPressCount==1);
 assert(cmd("STOP")=="ACK_STOP\r\n");
 assert(cmd("SET_PRIME,ON")=="ERROR,DATA_PENDING\r\n");
 assert(cmd("START")=="ERROR,DATA_PENDING\r\n");
 assert(cmd("SET_OMISSION_LIMITS,100,2400000")=="ERROR,DATA_PENDING\r\n");
 assert(cmd("GET_PRESS,1,1")=="PRESS_DATA,1,1,201\r\n");
 assert(cmd("ACK_BATCH,1")=="ACK_BATCH,1\r\n");
 assert(cmd("SET_PRIME,ON")=="ACK_PRIME,ON\r\n");
 cmd("STOP");assert(batchSnapshot.valid && batchPressCount==1);
}
void configureOmission(bool events) {
 cmd("SET_TASK,OMISSION");cmd("SET_ACTIVE,LEVER2");
 cmd("SET_OMISSION,1000,100,100,100,4000");
 if(events)assert(cmd("SET_PRESS_LOG,EVENTS")=="ACK_PRESS_LOG,EVENTS\r\n");
 cmd("START");
}
void testOmissionEventsAndLegacy() {
 resetGuiController();
 assert(cmd("SET_PRESS_LOG,EVENTS")=="ERROR,EVENTS_REQUIRES_OMISSION\r\n");
 configureOmission(true);auto output=Serial.output;
 mockNow=1100;handlePress(1,mockNow);
 assert(Serial.output.substr(output.size())=="OMISSION_PRESS,1,1,1100\r\n");
 assert(trialState==TRIAL_RUNNING && trialLever1==1 && !valveActive);
 output=Serial.output;mockNow=1200;handlePress(2,mockNow);
 assert(Serial.output.substr(output.size())=="OMISSION_PRESS,1,2,1200\r\nLEVER_PRESS,1,2,1200\r\nINTERVAL_RESET,1\r\nINTERVAL_END,1,RESET,2\r\n");
 output=Serial.output;handlePress(1,1250);assert(Serial.output==output);
 cmd("STOP");cmd("SET_PRESS_LOG,OFF");assert(!omissionPressEvents);
 cmd("SET_PRESS_LOG,EVENTS");cmd("SET_TASK,OMISSION");assert(!omissionPressEvents);
 resetGuiController();configureOmission(false);output=Serial.output;
 handlePress(1,1100);assert(Serial.output==output);handlePress(2,1200);
 assert(Serial.output.find("OMISSION_PRESS")==std::string::npos);
 assert(Serial.output.find("INTERVAL_END,1,RESET,2\r\n")!=std::string::npos);
}

unsigned int recordCount(const std::string &prefix) {
 unsigned int count=0;
 for(size_t pos=Serial.output.find(prefix);pos!=std::string::npos;pos=Serial.output.find(prefix,pos+1)) {
   if(pos==0 || Serial.output[pos-1]=='\n')count++;
 }
 return count;
}
void configureLimitedOmission(uint32_t rewards,uint32_t duration) {
 assert(cmd("SET_TASK,OMISSION")=="ACK_TASK,OMISSION\r\n");
 assert(cmd("SET_ACTIVE,LEVER2")=="ACK_ACTIVE,LEVER2\r\n");
 assert(cmd("SET_OMISSION,15000,0,1000,500,4000")=="ACK_OMISSION,15000,0,1000,500,4000\r\n");
 auto values=std::to_string(rewards)+","+std::to_string(duration);
 assert(cmd("SET_OMISSION_LIMITS,"+values)=="ACK_OMISSION_LIMITS,"+values+"\r\n");
 assert(cmd("SET_PRESS_LOG,EVENTS")=="ACK_PRESS_LOG,EVENTS\r\n");
 assert(cmd("START")=="ACK_START\r\nINTERVAL_START,1,"+std::to_string(mockNow)+"\r\n");
}
void detectedPress(byte id,unsigned long time) {
 mockNow=time;handlePress(id,time);
}
void testExactly100OmissionRewardsWithoutHost() {
 resetGuiController();configureLimitedOmission(100,0);
 // No host reads, CONTINUE commands or STOP commands throughout this session.
 for(unsigned int reward=1;reward<=100;reward++) {
   assert(sessionActive && trialState==TRIAL_RUNNING && trialNumber==reward);
   const auto deadline=trialStartedAt+15000;
   at(deadline-1);assert(omissionRewards==reward-1 && !valveActive);
   at(deadline);
   assert(omissionRewards==reward && valveActive && mockPins[solenoidPin]==HIGH);
   if(reward==100) {
     assert(!sessionActive && stopPending && trialState==NO_TRIAL);
     assert(recordCount("ACK_STOP")==0);
     assert(Serial.output.find("REWARD,100\r\nINTERVAL_END,100,REWARD,0\r\nOMISSION_STOP,REWARD_LIMIT\r\n")!=std::string::npos);
     assert(cmd("START")=="ERROR,STOP_IN_PROGRESS\r\n");
     assert(cmd("SET_OMISSION_LIMITS,1,1")=="ERROR,STOP_BEFORE_CONFIGURING\r\n");
   }
   at(deadline+solenoidMs-1);assert(valveActive);
   at(deadline+solenoidMs);assert(!valveActive && mockPins[solenoidPin]==LOW);
   if(reward<100) {
     at(deadline+solenoidMs+999);assert(trialNumber==reward);
     at(deadline+solenoidMs+1000);
   }
 }
 assert(mockRisingEdges[solenoidPin]==100 && omissionRewards==100);
 assert(recordCount("REWARD,")==100 && recordCount("INTERVAL_START,")==100);
 assert(recordCount("OMISSION_STOP,REWARD_LIMIT")==1 && recordCount("ACK_STOP")==1);
 assert(Serial.output.find(",ABORT,")==std::string::npos);
 at(mockNow+10000000);
 assert(!sessionActive && !stopPending && mockRisingEdges[solenoidPin]==100 && trialNumber==100);
}
void testPressesResetClockWithoutEarningRewards() {
 resetGuiController();configureLimitedOmission(100,0);
 detectedPress(1,2000); // Nonselected lever is logged but does not reset.
 assert(trialState==TRIAL_RUNNING && trialStartedAt==1000 && omissionRewards==0);
 for(unsigned int attempt=1;attempt<=3;attempt++) {
   const auto pressAt=trialStartedAt+14000;
   detectedPress(2,pressAt);
   assert(trialState==OMISSION_RESET_GAP && omissionRewards==0 && !valveActive);
   at(pressAt); // Zero reset delay starts a fresh full 15-second interval.
   assert(trialState==TRIAL_RUNNING && trialStartedAt==pressAt && trialNumber==attempt+1);
 }
 assert(mockNow>omissionSessionStartedAt+15000 && mockRisingEdges[solenoidPin]==0);
 detectedPress(1,trialStartedAt+1000);
 const auto deadline=trialStartedAt+15000;
 at(deadline-1);assert(omissionRewards==0);
 at(deadline);assert(omissionRewards==1 && mockRisingEdges[solenoidPin]==1);
 assert(recordCount("INTERVAL_RESET,")==3 && recordCount("REWARD,")==1);
 assert(recordCount("OMISSION_PRESS,")==5);
 assert(Serial.output.find("INTERVAL_END,4,REWARD,1\r\n")!=std::string::npos);
}
void testOmissionLimitsValidationAndSessionReset() {
 resetGuiController();
 for(auto value:{"", "100", "100,", ",1", "-1,100", "100,-1", "1.5,100", "+1,100", "1, 100", "1,1,1", "4294967296,1", "1,2147483648", "1,4294967296", "999999999999999999999999,1"}) {
   assert(cmd(std::string("SET_OMISSION_LIMITS,")+value)=="ERROR,INVALID_OMISSION_LIMITS\r\n");
 }
 assert(cmd("SET_OMISSION_LIMITS,4294967295,2147483647")=="ACK_OMISSION_LIMITS,4294967295,2147483647\r\n");
 assert(omissionRewardLimit==UINT32_MAX && omissionSessionDurationMs==INT32_MAX);
 assert(cmd("SET_OMISSION_LIMITS,0,0")=="ACK_OMISSION_LIMITS,0,0\r\n");
 configureLimitedOmission(2,60000);
 assert(cmd("SET_OMISSION_LIMITS,100,0")=="ERROR,STOP_BEFORE_CONFIGURING\r\n");
 assert(omissionRewardLimit==2 && omissionSessionDurationMs==60000);
 const auto started=omissionSessionStartedAt;
 at(trialStartedAt+15000);assert(omissionRewards==1);
 assert(cmd("START")=="ACK_START\r\n");
 assert(omissionRewards==1 && omissionSessionStartedAt==started && trialNumber==1);
 assert(cmd("STOP").empty());at(mockNow+solenoidMs);
 assert(omissionRewards==1 && omissionSessionStartedAt==started);
 const auto restartAt=mockNow;
 assert(cmd("START")=="ACK_START\r\nINTERVAL_START,1,"+std::to_string(restartAt)+"\r\n");
 assert(omissionRewards==0 && omissionSessionStartedAt==restartAt && omissionRewardLimit==2);
 cmd("STOP");
 assert(cmd("SET_TASK,OMISSION")=="ACK_TASK,OMISSION\r\n");
 assert(omissionRewardLimit==0 && omissionSessionDurationMs==0);
}
void testOmissionManualActiveLeverSelection() {
 for (auto selected : {"LEVER1", "LEVER2", "BOTH"}) {
   resetGuiController();
   cmd("SET_TASK,OMISSION");cmd(std::string("SET_ACTIVE,")+selected);
   cmd("SET_OMISSION,15000,0,1000,500,4000");
   cmd("SET_OMISSION_LIMITS,100,2400000");cmd("SET_PRESS_LOG,EVENTS");cmd("START");
   const bool both=std::string(selected)=="BOTH";
   const byte active=std::string(selected)=="LEVER2" ? 2 : 1;
   if (!both) {
     detectedPress(active==1 ? 2 : 1,2000);
     assert(trialState==TRIAL_RUNNING && trialStartedAt==1000 && omissionRewards==0);
     assert(recordCount("INTERVAL_RESET,")==0 && recordCount("OMISSION_PRESS,")==1);
   }
   detectedPress(active,3000);
   assert(trialState==OMISSION_RESET_GAP && omissionRewards==0);
   at(3000);assert(trialStartedAt==3000 && trialNumber==2);
   if (both) {
     detectedPress(2,4000);
     assert(trialState==OMISSION_RESET_GAP && omissionRewards==0);
     at(4000);assert(trialStartedAt==4000 && trialNumber==3);
     assert(recordCount("INTERVAL_RESET,")==2);
   } else assert(recordCount("INTERVAL_RESET,")==1);
 }
}
void testDurationCutoffSurvivesPressResets() {
 resetGuiController();configureLimitedOmission(100,40000);
 detectedPress(2,15000);at(15000);
 detectedPress(2,29000);at(29000);
 assert(trialNumber==3 && omissionSessionStartedAt==1000 && omissionRewards==0);
 at(40999);assert(sessionActive && trialState==TRIAL_RUNNING);
 at(41000);assert(!sessionActive && !stopPending && !valveActive);
 assert(Serial.output.find("INTERVAL_END,3,ABORT,0\r\nOMISSION_STOP,TIME_LIMIT\r\nACK_STOP\r\n")!=std::string::npos);
 assert(recordCount("REWARD,")==0 && mockRisingEdges[solenoidPin]==0);
 at(1000000);assert(trialNumber==3 && omissionRewards==0);
 // A duration boundary equal to the withholding deadline wins: no new pulse.
 resetGuiController();configureLimitedOmission(100,15000);at(16000);
 assert(!sessionActive && omissionRewards==0 && mockRisingEdges[solenoidPin]==0);
 assert(recordCount("OMISSION_STOP,TIME_LIMIT")==1);
 // A reset delay is part of session time and cannot extend the cutoff.
 resetGuiController();configureLimitedOmission(100,14500);
 omissionResetDelayMs=1000;detectedPress(2,15000);at(15500);
 assert(!sessionActive && trialNumber==1 && omissionRewards==0);
 assert(recordCount("INTERVAL_END,")==1 && recordCount("OMISSION_STOP,TIME_LIMIT")==1);
}
void testTimeCutoffFinishesStartedPulse() {
 resetGuiController();configureLimitedOmission(100,15100);
 at(16000);assert(omissionRewards==1 && valveActive);
 at(16100);assert(!sessionActive && stopPending && valveActive);
 assert(recordCount("OMISSION_STOP,TIME_LIMIT")==1 && recordCount("ACK_STOP")==0);
 assert(Serial.output.find("INTERVAL_END,1,REWARD,0\r\nOMISSION_STOP,TIME_LIMIT\r\n")!=std::string::npos);
 assert(Serial.output.find(",ABORT,")==std::string::npos);
 at(16274);assert(valveActive && stopPending);
 at(16275);assert(!valveActive && !stopPending && mockPins[solenoidPin]==LOW);
 assert(recordCount("ACK_STOP")==1 && mockRisingEdges[solenoidPin]==1);
 at(100000);assert(mockRisingEdges[solenoidPin]==1 && trialNumber==1);
}
void testPrimingLegacyAndOtherTasksIgnoreOmissionLimits() {
 resetGuiController();
 cmd("SET_TASK,OMISSION");cmd("SET_OMISSION,15000,0,0,0,4000");
 cmd("SET_OMISSION_LIMITS,1,0");cmd("SET_PRIME,ON");
 assert(omissionRewards==0 && !valveActive);cmd("SET_PRIME,OFF");
 cmd("START");at(16000);
 assert(omissionRewards==1 && mockRisingEdges[solenoidPin]==2);
 assert(!sessionActive && recordCount("OMISSION_STOP,REWARD_LIMIT")==1);
 // Older scripts omit the optional command: automatic intervals remain unlimited.
 resetGuiController();configureOmission(false);
 for(unsigned int reward=1;reward<=101;reward++) {
   at(trialStartedAt+1000);at(mockNow+solenoidMs);at(mockNow+100);
 }
 assert(sessionActive && omissionRewards==101 && mockRisingEdges[solenoidPin]==101);
 assert(recordCount("OMISSION_STOP,")==0);
 // Even configured limits affect only omission mode in the single shared sketch.
 resetGuiController();cmd("SET_TASK,IMMEDIATE");cmd("SET_OMISSION_LIMITS,1,1");cmd("START");
 at(5000);assert(sessionActive && omissionRewards==0);
 detectedPress(2,5100);servicePressQueue(mockNow);
 assert(valveActive && omissionRewards==0 && recordCount("OMISSION_STOP,")==0);
}
void testOmissionDurationClockWrap() {
 // Match unsigned-long rollover on both the native host and the 32-bit MCU.
 resetGuiController();mockNow=ULONG_MAX-500;
 configureLimitedOmission(100,1000);
 at(ULONG_MAX);assert(sessionActive);
 at(498);assert(sessionActive);
 at(499);assert(!sessionActive && omissionRewards==0);
 assert(recordCount("OMISSION_STOP,TIME_LIMIT")==1);
}
int main() {
 testReadback();testPrimingAckOrder();testPriming();testBusyAndPulseIndependence();
 testBatchSilenceAndRetention();testOmissionEventsAndLegacy();
 testExactly100OmissionRewardsWithoutHost();testPressesResetClockWithoutEarningRewards();
 testOmissionLimitsValidationAndSessionReset();testOmissionManualActiveLeverSelection();
 testDurationCutoffSurvivesPressResets();
 testTimeCutoffFinishesStartedPulse();testPrimingLegacyAndOtherTasksIgnoreOmissionLimits();
 testOmissionDurationClockWrap();
 std::cout<<"GUI hardware checks, omission reward/time caps, reset timing, prime watchdog and batch isolation passed.\n";
}
