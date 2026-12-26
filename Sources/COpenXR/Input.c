#include "Internal.h"
#include <math.h>

static const char *hands[] = {"/user/hand/left","/user/hand/right"};
static const char *names[] = {"grip","aim","trigger","squeeze","stick","click","primary","secondary","vibration"};
static const XrActionType types[] = {
    XR_ACTION_TYPE_POSE_INPUT, XR_ACTION_TYPE_POSE_INPUT, XR_ACTION_TYPE_FLOAT_INPUT,
    XR_ACTION_TYPE_FLOAT_INPUT, XR_ACTION_TYPE_VECTOR2F_INPUT, XR_ACTION_TYPE_BOOLEAN_INPUT,
    XR_ACTION_TYPE_BOOLEAN_INPUT, XR_ACTION_TYPE_BOOLEAN_INPUT, XR_ACTION_TYPE_VIBRATION_OUTPUT
};

static bool suggest(AXRuntime *r, const char *profile) {
    XrActionSuggestedBinding bindings[2*ActionCount];
    XrInteractionProfileSuggestedBinding info = {XR_TYPE_INTERACTION_PROFILE_SUGGESTED_BINDING};
    CHECK(r->StringToPath(r->instance,profile,&info.interactionProfile));
    for (int i=0;i<2;i++) {
        const char *paths[] = {"/input/grip/pose","/input/aim/pose","/input/trigger/value","/input/squeeze/value",
            "/input/thumbstick","/input/thumbstick/click",i?"/input/a/click":"/input/x/click",
            i?"/input/b/click":"/input/y/click","/output/haptic"};
        for (int j=0;j<ActionCount;j++) {
            char path[128];
            snprintf(path,sizeof(path),"%s%s",hands[i],paths[j]);
            XrActionSuggestedBinding *binding = &bindings[info.countSuggestedBindings++];
            binding->action = r->action[j];
            CHECK(r->StringToPath(r->instance,path,&binding->binding));
        }
    }
    info.suggestedBindings = bindings;
    return XR_SUCCEEDED(r->SuggestInteractionProfileBindings(r->instance,&info));
}

bool ax_actions(AXRuntime *r) {
    XrActionSetCreateInfo set = {XR_TYPE_ACTION_SET_CREATE_INFO,NULL,"game","Gameplay",0};
    CHECK(r->CreateActionSet(r->instance,&set,&r->actions));
    for (int i=0;i<2;i++) {
        CHECK(r->StringToPath(r->instance,hands[i],&r->side[i]));
    }
    for (int j=0;j<ActionCount;j++) {
        XrActionCreateInfo action = {XR_TYPE_ACTION_CREATE_INFO};
        snprintf(action.actionName,sizeof(action.actionName),"%s",names[j]);
        snprintf(action.localizedActionName,sizeof(action.localizedActionName),"%s",names[j]);
        action.actionType=types[j];
        action.countSubactionPaths=2;
        action.subactionPaths=r->side;
        CHECK(r->CreateAction(r->actions,&action,&r->action[j]));
    }
    bool touch = suggest(r,"/interaction_profiles/oculus/touch_controller");
    bool pico = r->pico && suggest(r,"/interaction_profiles/bytedance/pico4_controller");
    if (!touch && !pico) return fail(r,"No supported Touch or PICO bindings",0);
    XrSessionActionSetsAttachInfo attach = {XR_TYPE_SESSION_ACTION_SETS_ATTACH_INFO,NULL,1,&r->actions};
    CHECK(r->AttachSessionActionSets(r->session,&attach));
    for (int i=0;i<2;i++) {
        for (int j=Grip;j<=Aim;j++) {
            XrActionSpaceCreateInfo space = {XR_TYPE_ACTION_SPACE_CREATE_INFO,NULL,r->action[j],r->side[i]};
            space.poseInActionSpace.orientation.w=1;
            CHECK(r->CreateActionSpace(r->session,&space,&r->poses[i][j]));
        }
    }
    return true;
}

bool ax_input(AXRuntime *r, AXFrame *frame) {
    XrActiveActionSet active = {r->actions,XR_NULL_PATH};
    XrActionsSyncInfo sync = {XR_TYPE_ACTIONS_SYNC_INFO,NULL,1,&active};
    XrResult result = r->SyncActions(r->session,&sync);
    if (result==XR_SESSION_NOT_FOCUSED) { frame->focused=false; return true; }
    CHECK(result);
    for (int i=0;i<2;i++) {
        AXHand *h = &frame->hands[i];
        XrInteractionProfileState profile = {XR_TYPE_INTERACTION_PROFILE_STATE};
        CHECK(r->GetCurrentInteractionProfile(r->session,r->side[i],&profile));
        if (profile.interactionProfile!=r->profile[i]) {
            r->profile[i]=profile.interactionProfile;
            h->reset=true;
        }
        for (int j=Grip;j<Vibration;j++) {
            XrActionStateGetInfo get = {XR_TYPE_ACTION_STATE_GET_INFO,NULL,r->action[j],r->side[i]};
            if (j<=Aim) {
                XrActionStatePose state = {XR_TYPE_ACTION_STATE_POSE};
                CHECK(r->GetActionStatePose(r->session,&get,&state));
                if (!state.isActive) continue;
                XrSpaceVelocity speed = {XR_TYPE_SPACE_VELOCITY};
                XrSpaceLocation loc = {XR_TYPE_SPACE_LOCATION,&speed};
                CHECK(r->LocateSpace(r->poses[i][j],r->origin,frame->time,&loc));
                const XrSpaceLocationFlags tracked = XR_SPACE_LOCATION_POSITION_TRACKED_BIT | XR_SPACE_LOCATION_ORIENTATION_TRACKED_BIT |
                    XR_SPACE_LOCATION_POSITION_VALID_BIT | XR_SPACE_LOCATION_ORIENTATION_VALID_BIT;
                if ((loc.locationFlags & tracked)!=tracked) continue;
                if (j==Grip) {
                    h->gripValid=true;
                    h->grip=pose(loc.pose);
                    h->velocityValid=(speed.velocityFlags & XR_SPACE_VELOCITY_LINEAR_VALID_BIT)!=0;
                    if (h->velocityValid) h->velocity=(AXVector){speed.linearVelocity.x,speed.linearVelocity.y,speed.linearVelocity.z};
                } else { h->aimValid=true; h->aim=pose(loc.pose); }
            } else if (j<=Squeeze) {
                XrActionStateFloat state = {XR_TYPE_ACTION_STATE_FLOAT};
                CHECK(r->GetActionStateFloat(r->session,&get,&state));
                if (!state.isActive) continue;
                if (j==Select) h->trigger=state.currentState; else h->squeeze=state.currentState;
            } else if (j==Stick) {
                XrActionStateVector2f state = {XR_TYPE_ACTION_STATE_VECTOR2F};
                CHECK(r->GetActionStateVector2f(r->session,&get,&state));
                if (!state.isActive) continue;
                h->stickX=state.currentState.x;
                h->stickY=state.currentState.y;
            } else {
                XrActionStateBoolean state = {XR_TYPE_ACTION_STATE_BOOLEAN};
                CHECK(r->GetActionStateBoolean(r->session,&get,&state));
                if (!state.isActive) continue;
                if (j==Click) h->click=state.currentState;
                if (j==Primary) h->primary=state.currentState;
                if (j==Secondary) h->secondary=state.currentState;
            }
            h->active |= 1u<<j;
        }
    }
    return true;
}

void ax_pulse(AXRuntime *r, int side, float strength, float seconds) {
#ifdef ADA_XR_NO_HAPTICS
    return;
#endif
    if (!r->focused || side<0 || side>1 || !isfinite(strength) || !isfinite(seconds)) return;
    XrHapticActionInfo info = {XR_TYPE_HAPTIC_ACTION_INFO,NULL,r->action[Vibration],r->side[side]};
    if (seconds<=0 || strength<=0) { r->StopHapticFeedback(r->session,&info); return; }
    XrHapticVibration pulse = {XR_TYPE_HAPTIC_VIBRATION,NULL,(XrDuration)(fminf(seconds,0.5f)*1e9f),
                               XR_FREQUENCY_UNSPECIFIED,fminf(strength,1)};
    r->ApplyHapticFeedback(r->session,&info,(const XrHapticBaseHeader *)&pulse);
}
