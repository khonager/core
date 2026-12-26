package qa.rumble;

import android.app.Instrumentation;
import android.app.UiAutomation;
import android.accessibilityservice.AccessibilityServiceInfo;
import android.graphics.Rect;
import android.os.Bundle;
import android.os.SystemClock;
import android.util.Base64;
import android.view.accessibility.AccessibilityNodeInfo;
import org.json.JSONArray;
import org.json.JSONObject;
import java.nio.charset.StandardCharsets;

// Test-only instrumentation. Reading the active tree directly avoids the
// mandatory one-second quiet period in 'uiautomator dump' while music plays.
public final class Observe extends Instrumentation {
    @Override public void onCreate(Bundle args) {
        super.onCreate(args);
        start();
    }

    private String str(CharSequence value) {
        return value == null ? "" : value.toString();
    }
    private void collect(AccessibilityNodeInfo node, JSONArray rows) throws Exception {
        if (node == null || rows.length() >= 400) return;
        Rect r = new Rect();
        node.getBoundsInScreen(r);
        if (node.isVisibleToUser() && !r.isEmpty()) {
            JSONObject row = new JSONObject();
            row.put("text", str(node.getText()));
            String description = str(node.getContentDescription());
            row.put("content-desc", description.isEmpty() ? str(node.getTooltipText()) : description);
            row.put("class", str(node.getClassName()));
            row.put("resource-id", str(node.getViewIdResourceName()));
            row.put("package", str(node.getPackageName()));
            row.put("focused", Boolean.toString(node.isFocused()));
            row.put("enabled", Boolean.toString(node.isEnabled()));
            row.put("clickable", Boolean.toString(node.isClickable()));
            row.put("bounds", r.toShortString());
            rows.put(row);
        }
        for (int i = 0; i < node.getChildCount(); i++) collect(node.getChild(i), rows);
    }

    @Override public void onStart() {
        UiAutomation ui = getUiAutomation();
        AccessibilityServiceInfo si = ui.getServiceInfo();
        si.flags |= AccessibilityServiceInfo.FLAG_REPORT_VIEW_IDS |
            AccessibilityServiceInfo.FLAG_INCLUDE_NOT_IMPORTANT_VIEWS;
        ui.setServiceInfo(si);
        long end = SystemClock.elapsedRealtime() + 25 * 60_000;
        while (SystemClock.elapsedRealtime() < end) {
            JSONArray rows = new JSONArray();
            try {
                collect(ui.getRootInActiveWindow(), rows);
            } catch (Exception duringChange) {
                rows = new JSONArray();
            }
            Bundle packet = new Bundle();
            packet.putString("screen", Base64.encodeToString(
                rows.toString().getBytes(StandardCharsets.UTF_8), Base64.NO_WRAP));
            sendStatus(1, packet);
            SystemClock.sleep(300);
        }
        finish(0, new Bundle());
    }
}
