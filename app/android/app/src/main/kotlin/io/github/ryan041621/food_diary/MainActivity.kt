package io.github.ryan041621.food_diary

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.widget.Toast
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var csv: String? = null
    private val menuBoard by lazy { MenuBoardReader(applicationContext) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val saved = getSharedPreferences("food_diary", Context.MODE_PRIVATE)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "food_diary/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "readSaved" -> result.success(saved.all.filterValues { it is String })
                    "writeSaved" -> {
                        // 값이 null이면 putString이 항목을 지운다.
                        saved.edit().putString(call.argument("key"), call.argument("value")).apply()
                        result.success(null)
                    }
                    "saveCsv" -> {
                        csv = call.argument("text")
                        chooseCsvFile(call.argument("name"))
                        result.success(null)
                    }
                    "readMenuBoard" ->
                        menuBoard.read(call.argument("photo")!!, call.argument("origin")!!) { menus, error ->
                            if (menus != null) result.success(menus) else result.error("MENU_BOARD", error, null)
                        }
                    else -> result.notImplemented()
                }
            }
    }

    private fun chooseCsvFile(name: String?) {
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("text/csv")
            .putExtra(Intent.EXTRA_TITLE, name)
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, SAVE_CSV)
        } catch (_: ActivityNotFoundException) {
            csv = null
            toast("파일을 저장할 앱을 찾지 못했어요.")
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != SAVE_CSV) {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val text = csv
        csv = null
        val target = data?.data
        if (resultCode != Activity.RESULT_OK || target == null) return
        val done = text != null && runCatching {
            contentResolver.openOutputStream(target, "wt")!!.use { it.write(text.toByteArray()) }
        }.isSuccess
        toast(if (done) "파일을 저장했어요." else "파일을 저장하지 못했어요. 다시 시도해 주세요.")
    }

    private fun toast(message: String) = Toast.makeText(this, message, Toast.LENGTH_LONG).show()

    private companion object {
        const val SAVE_CSV = 4107
    }
}
