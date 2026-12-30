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
        val groups=w.rows(week).groupBy { it.aisle }
        if (groups.isEmpty()) lines+=localize("empty_list")
        Data.catalog.aisles.filter { it in groups }.forEach { aisle ->
            val rows=groups.getValue(aisle)
            lines+=localize(aisle).uppercase()
            rows.forEach { row ->
                val name=row.custom?.name ?: Data.catalog.displayNames[w.language]?.get(row.name) ?: row.name
                var s=(if("$week/"+row.signature in w.checked) "✓ " else "○ ")+name+" · "+row.formatted(w.language)
                if(row.estimated) s+=" · "+localize("estimated")
                if(!hidePrices) s+=" · "+(inventory.purchase(row,pro).cost?.let { money(it) } ?: localize("unpriced"))
                lines+=s
            }
        }
        return lines.joinToString("\n")
    }
    fun png(text:String,title:String="Panlio",more:String="+{n}",context:android.content.Context?=null):ByteArray {
        val bitmap=Bitmap.createBitmap(1080,1350,Bitmap.Config.ARGB_8888)
        bitmap.setHasAlpha(false)
        val canvas=Canvas(bitmap)
        canvas.drawColor(0xFFFAF6F0.toInt())
        val paint=TextPaint(Paint.ANTI_ALIAS_FLAG)
        fun line(s:String,x:Float,y:Float,width:Float,size:Float,color:Long,bold:Boolean) {
            paint.color=color.toInt()
            paint.typeface=when {
                size>55f -> Typeface.create(Typeface.SERIF,Typeface.BOLD)
                context!=null -> context.resources.getFont(if (bold) R.font.inter700 else R.font.inter500)
                bold -> Typeface.DEFAULT_BOLD
                else -> Typeface.DEFAULT
            }
            paint.textSize=size
            canvas.drawText(TextUtils.ellipsize(s,paint,width,TextUtils.TruncateAt.END).toString(),x,y,paint)
        }
        line(title,64f,115f,950f,66f,0xFF1F1B18,true)
        line(text.substringBefore('\n').removePrefix("Panlio · "),66f,162f,940f,26f,0xFF715F50,false)
        fun item(s:String)=s.startsWith("✓") || s.startsWith("○")
        val body=text.lines().drop(1)
        val visible=body.take(15).toMutableList()
        if (body.size>1 && !item(visible.last())) visible.removeAt(visible.lastIndex)
        visible.forEachIndexed { i,s ->
            val y=195f+i*63f
            val heading=!item(s)
            val accent=if (i%2==0) 0xFF2D6E4E else 0xFFAD3C1E
            paint.color=(if (heading) accent else 0xFFFFFEFC).toInt()
            val width=if (heading) 670f else 960f
            val radius=if (heading) 27f else 16f
            canvas.drawRoundRect(60f,y,60f+width,y+54f,radius,radius,paint)
            line(s,84f,y+37f,width-48f,28f,if (heading) 0xFFFFFFFF else 0xFF211D19,heading)
        }
        val remaining=body.drop(visible.size).count(::item)
        if (remaining>0) line(more.replace("{n}",remaining.toString()),74f,1180f,930f,30f,0xFFAD3C1E,true)
        paint.color=0xFFF1E8DC.toInt()
        canvas.drawRoundRect(435f,1235f,645f,1305f,35f,35f,paint)
        line("Panlio",478f,1284f,155f,38f,0xFFAD3C1E,true)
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
                file.writeBytes(ShareCardRenderer.png(text,t("grocery_list"),t("more"),activity))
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
