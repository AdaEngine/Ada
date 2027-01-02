#include "Internal.h"

#include <math.h>

_Static_assert(sizeof(((AXSkeleton *)0)->joints)/sizeof(AXJoint)==XR_HAND_JOINT_COUNT_EXT, "Hand joint ABI");

void ax_start_hands(AXRuntime *r) {
    if (!r->handTracking) return;
    PFN_xrGetSystemProperties properties = NULL;
    if (XR_FAILED(r->get(r->instance,"xrGetSystemProperties",(PFN_xrVoidFunction *)&properties)) || !properties) return;
    XrSystemHandTrackingPropertiesEXT support = {XR_TYPE_SYSTEM_HAND_TRACKING_PROPERTIES_EXT};
    XrSystemProperties system = {XR_TYPE_SYSTEM_PROPERTIES,&support};
    if (XR_FAILED(properties(r->instance,r->system,&system)) || !support.supportsHandTracking) return;
    if (XR_FAILED(r->get(r->instance,"xrCreateHandTrackerEXT",(PFN_xrVoidFunction *)&r->createTracker)) ||
        XR_FAILED(r->get(r->instance,"xrDestroyHandTrackerEXT",(PFN_xrVoidFunction *)&r->destroyTracker)) ||
        XR_FAILED(r->get(r->instance,"xrLocateHandJointsEXT",(PFN_xrVoidFunction *)&r->locateJoints)) ||
        !r->createTracker || !r->destroyTracker || !r->locateJoints) return;
    XrHandTrackingDataSourceEXT optical = XR_HAND_TRACKING_DATA_SOURCE_UNOBSTRUCTED_EXT;
    XrHandTrackingDataSourceInfoEXT sources = {XR_TYPE_HAND_TRACKING_DATA_SOURCE_INFO_EXT,NULL,1,&optical};
    for (int i=0;i<2;i++) {
        XrHandTrackerCreateInfoEXT info = {XR_TYPE_HAND_TRACKER_CREATE_INFO_EXT,r->handSource ? &sources : NULL,
                                           i ? XR_HAND_RIGHT_EXT : XR_HAND_LEFT_EXT,XR_HAND_JOINT_SET_DEFAULT_EXT};
        XrHandTrackerEXT tracker = XR_NULL_HANDLE;
        if (XR_SUCCEEDED(r->createTracker(r->session,&info,&tracker))) r->trackers[i]=tracker;
    }
}

void ax_locate_hands(AXRuntime *r, AXFrame *frame) {
    memset(frame->skeletons,0,sizeof(frame->skeletons));
    XrHandJointsLocateInfoEXT info = {XR_TYPE_HAND_JOINTS_LOCATE_INFO_EXT,NULL,r->origin,frame->time};
    const XrSpaceLocationFlags tracked = XR_SPACE_LOCATION_POSITION_VALID_BIT | XR_SPACE_LOCATION_POSITION_TRACKED_BIT |
        XR_SPACE_LOCATION_ORIENTATION_VALID_BIT | XR_SPACE_LOCATION_ORIENTATION_TRACKED_BIT;
    for (int i=0;i<2;i++) {
        if (!r->trackers[i]) continue;
        XrHandJointLocationEXT joints[XR_HAND_JOINT_COUNT_EXT] = {0};
        XrHandTrackingDataSourceStateEXT source = {XR_TYPE_HAND_TRACKING_DATA_SOURCE_STATE_EXT};
        XrHandJointLocationsEXT result = {XR_TYPE_HAND_JOINT_LOCATIONS_EXT,r->handSource ? &source : NULL,
                                          XR_FALSE,XR_HAND_JOINT_COUNT_EXT,joints};
        if (XR_FAILED(r->locateJoints(r->trackers[i],&info,&result)) || !result.isActive ||
            result.jointCount!=XR_HAND_JOINT_COUNT_EXT) continue;
        if (r->handSource && (!source.isActive || source.dataSource!=XR_HAND_TRACKING_DATA_SOURCE_UNOBSTRUCTED_EXT)) continue;
        for (int j=0;j<XR_HAND_JOINT_COUNT_EXT;j++) {
            XrHandJointLocationEXT joint = joints[j];
            if ((joint.locationFlags & tracked)!=tracked) continue;
            XrVector3f p = joint.pose.position;
            XrQuaternionf q = joint.pose.orientation;
            float norm = q.x*q.x + q.y*q.y + q.z*q.z + q.w*q.w;
            if (!isfinite(p.x) || !isfinite(p.y) || !isfinite(p.z) || !(norm>0.99f && norm<1.01f)) continue;
            float radius = isfinite(joint.radius) && joint.radius>0 ? joint.radius : 0;
            frame->skeletons[i].joints[j]=(AXJoint){pose(joint.pose),radius,true};
        }
    }
}

void ax_stop_hands(AXRuntime *r) {
    for (int i=0;i<2;i++) {
        if (r->trackers[i]) r->destroyTracker(r->trackers[i]);
        r->trackers[i]=XR_NULL_HANDLE;
    }
}
