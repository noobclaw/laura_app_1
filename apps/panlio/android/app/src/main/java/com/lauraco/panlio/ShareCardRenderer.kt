package com.lauraco.panlio

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.text.TextPaint
import android.text.TextUtils
import androidx.compose.runtime.*
import androidx.compose.material3.Text
import java.io.ByteArrayOutputStream

object ShareCardRenderer {
    fun text(w:Workspace,week:Int,hidePrices:Boolean,pro:Boolean=false,localize:(String)->String={it}):String {
        val lines=mutableListOf("Panlio · r"+w.revision+" · "+timestamp(w.stamp))
        val inventory=w.available(week)
        w.rows(week).groupBy { it.aisle }.toSortedMap().forEach { (aisle,rows) ->
            lines+=localize(aisle).uppercase()
            rows.forEach { row ->
                var s=(if("$week/"+row.signature in w.checked) "✓ " else "○ ")+row.name+" · "+row.label
                if(row.estimated) s+=" · "+localize("estimated")
                if(!hidePrices) s+=" · "+(inventory.purchase(row,pro).cost?.let { money(it) } ?: localize("unpriced"))
                lines+=s
            }
        }
        return lines.joinToString("\n")
    }
    fun png(text:String):ByteArray {
        val bitmap=Bitmap.createBitmap(1080,1350,Bitmap.Config.ARGB_8888)
        bitmap.setHasAlpha(false)
        val canvas=Canvas(bitmap)
        canvas.drawColor(0xFFFAF6F0.toInt())
        val paint=TextPaint(Paint.ANTI_ALIAS_FLAG)
        fun line(s:String,x:Float,y:Float,width:Float,size:Float,color:Long,bold:Boolean) {
            paint.color=color.toInt()
            paint.typeface=if(bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
            paint.textSize=size
            canvas.drawText(TextUtils.ellipsize(s,paint,width,TextUtils.TruncateAt.END).toString(),x,y,paint)
        }
        line("Panlio",64f,123f,940f,80f,0xFFD64E2A,true)
        line(text.substringBefore('\n'),64f,182f,940f,28f,0xFF1F1B18,false)
        val body=text.lines().drop(1)
        val cols=if(body.size>32) 2 else 1
        val rows=maxOf(1,(body.size+cols-1)/cols)
        val gap=minOf(60f,1050f/rows)
        body.forEachIndexed { i,s ->
            val heading=!s.startsWith("✓") && !s.startsWith("○")
            line(s,64f+(i/rows)*480f,245f+(i%rows)*gap,if(cols==1) 945f else 460f,
                minOf(if(cols==1) 34f else 23f,gap*.7f),if(heading) 0xFF2D6E4E else 0xFF1F1B18,heading)
        }
        val bytes=ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG,100,bytes)
        bitmap.recycle()
        return bytes.toByteArray()
    }
}
@Composable fun Kitchen.ShareView() {
    var hide by remember { mutableStateOf(true) }
    val text=ShareCardRenderer.text(w,week,hide,store.pro) { t(it) }
    fun share(png:Boolean) {
        runCatching {
            val intent=Intent(Intent.ACTION_SEND)
            if(png) {
                val file=exportFile("Panlio-"+w.revision+".png")
                file.writeBytes(ShareCardRenderer.png(text))
                intent.type="image/png"
                intent.putExtra(Intent.EXTRA_STREAM,exportUri(file))
                intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } else {
                intent.type="text/plain"
                intent.putExtra(Intent.EXTRA_TEXT,text)
            }
            activity.startActivity(Intent.createChooser(intent,t("share")))
        }.onFailure { error="failed" }
    }
    Flag(t("hide_prices"),hide) { hide=it }
    MainButton(t("share")+" · PNG") { share(true) }
    Pill(t("text_list")) { share(false) }
    Tile { Text(text) }
}
