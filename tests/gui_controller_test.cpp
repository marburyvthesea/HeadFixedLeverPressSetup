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
 resetGuiController();static_assert(solenoidMs==325,"Preserve rig calibration");
 assert(cmd("GET_CAPABILITIES")=="CAPABILITIES,GUI1,325\r\n");
 assert(cmd("GET_LEVERS")=="LEVERS,RELEASED,RELEASED,0,1,0,1,0,325\r\n");
 mockPins[lever2.noPin]=LOW;mockPins[lever2.ncPin]=HIGH;
 assert(cmd("GET_LEVERS")=="LEVERS,RELEASED,PRESSED,0,1,1,0,0,325\r\n");
 mockPins[lever1.noPin]=LOW;mockPins[lever1.ncPin]=LOW;
 mockPins[lever2.noPin]=HIGH;mockPins[lever2.ncPin]=HIGH;
 assert(cmd("GET_LEVERS")=="LEVERS,INVALID,INVALID,1,1,0,0,0,325\r\n");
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
 assert(cmd("GET_LEVERS")=="LEVERS,RELEASED,RELEASED,0,1,0,1,1,325\r\n");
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
 at(1324);assert(valveActive);at(1325);assert(!valveActive && !stopPending);
 assert(mockPins[solenoidPin]==LOW && Serial.output.find("ACK_STOP\r\n")!=std::string::npos);
}
void configureBatch() {
 cmd("SET_TASK,TRIAL");cmd("SET_ACTIVE,LEVER2");
 cmd("SET_TRIAL,1000,100,100,4000");cmd("SET_PRESS_LOG,BATCH");cmd("START");
}
void testBatchSilenceAndRetention() {
 resetGuiController();configureBatch();auto output=Serial.output;
 for(auto request:{"GET_LEVERS","GET_CAPABILITIES","SET_PRIME,ON","SET_PRIME,OFF","SET_PRESS_LOG,EVENTS"}) {
   assert(cmd(request).empty());assert(Serial.output==output && !primeActive);
 }
 handlePress(2,1100);at(2000);assert(valveActive);
 for(auto request:{"GET_LEVERS","GET_CAPABILITIES","SET_PRIME,ON","SET_PRIME,OFF"}) {
   assert(cmd(request).empty());assert(Serial.output==output && !primeActive);
 }
 at(2324);assert(valveActive && Serial.output==output);
 at(2325);assert(!valveActive && Serial.output.substr(output.size())=="ERROR,BATCH_BUSY\r\n");
 assert(batchSnapshot.valid && !batchSnapshot.acknowledged && batchPressCount==1);
 assert(cmd("STOP")=="ACK_STOP\r\n");
 assert(cmd("SET_PRIME,ON")=="ERROR,DATA_PENDING\r\n");
 assert(cmd("START")=="ERROR,DATA_PENDING\r\n");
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
int main() {
 testReadback();testPrimingAckOrder();testPriming();testBusyAndPulseIndependence();
 testBatchSilenceAndRetention();testOmissionEventsAndLegacy();
 std::cout<<"GUI hardware checks, manual prime watchdog, omission events and batch isolation passed.\n";
}
