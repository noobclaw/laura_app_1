package com.lauraco.panlio

import androidx.compose.runtime.*
import androidx.compose.material3.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import android.os.Bundle
import android.content.res.Configuration
import android.content.Intent
import android.net.Uri
import android.util.AtomicFile
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import com.google.android.play.core.review.ReviewManagerFactory
import java.io.File
import java.util.Locale
import java.text.NumberFormat
import java.text.DateFormat
import java.util.Date
import kotlinx.serialization.encodeToString

val languages=listOf("en","zh-Hant","zh-Hans","ja","ko","de","fr","es","pt-BR","it")
val names=listOf("English","繁體中文","简体中文","日本語","한국어","Deutsch","Français","Español","Português (Brasil)","Italiano")
val slots=listOf("breakfast","lunch","dinner")
val tabs=listOf("plan","list","recipes","pantry")
fun money(cents:Long):String=NumberFormat.getCurrencyInstance().format(cents/100.0)
fun now()=System.currentTimeMillis()/1000
fun timestamp(seconds:Long):String=DateFormat.getDateTimeInstance(DateFormat.MEDIUM,DateFormat.SHORT).format(Date(seconds*1000))

class Kitchen(val activity:MainActivity) {
    val store=SubscriptionStore(activity.applicationContext)
    val prefs=activity.getSharedPreferences("usage",0)
    private val file=AtomicFile(File(activity.filesDir,"workspace.mealpack"))
    var error by mutableStateOf("")
    private val language=when(val l=Locale.getDefault().language) {
        "zh" -> if(Locale.getDefault().country in listOf("TW","HK","MO")) "zh-Hant" else "zh-Hans"
        "pt" -> "pt-BR"
        else -> l.takeIf { it in languages } ?: "en"
    }
    var w by mutableStateOf(runCatching { Workspace.decode(file.readFully()) }.getOrElse {
        if(file.baseFile.exists()) error="failed"
        Workspace(language=language)
    })
        private set
    private var cached=""
    private var localized:android.content.Context=activity
    fun t(key:String):String {
        if(cached!=w.language) {
            cached=w.language
            val locale=Locale.forLanguageTag(when(cached) { "zh-Hant" -> "zh-TW"; "zh-Hans" -> "zh-CN"; else -> cached })
            localized=activity.createConfigurationContext(Configuration(activity.resources.configuration).apply { setLocale(locale) })
        }
        return stringIds[key]?.let { localized.getString(it) } ?: key
    }
    var quota by mutableStateOf(runCatching { Data.json.decodeFromString<Quota>(prefs.getString("quota","").orEmpty()) }.getOrDefault(Quota()))
    var page by mutableStateOf("")
    var wall by mutableStateOf<String?>(null)
    var tab by mutableIntStateOf(0)
    var week by mutableIntStateOf(Workspace.monday)
    var day by mutableIntStateOf(0)
    var picker by mutableStateOf("")
    var draft by mutableStateOf<Recipe?>(null)
    var pending by mutableStateOf<Workspace?>(null)
    var mode by mutableStateOf("aisles")
    val rows by derivedStateOf { w.rows(week) }
    val inventory by derivedStateOf { w.available(week) }
    fun update(next:Workspace):Boolean {
        val value=next.copy(revision=maxOf(next.revision,w.revision)+1,stamp=now())
        return runCatching {
            val data=value.snapshot()
            val stream=file.startWrite()
            try { stream.write(data); file.finishWrite(stream) }
            catch(e:Exception) { file.failWrite(stream); throw e }
            w=value
            true
        }.getOrElse { error="failed"; false }
    }
    fun back() { if(wall!=null) wall=null else { page=""; draft=null; pending=null } }
    fun lock(key:String)=t(key)+if(store.pro) "" else " 🔒"
    fun gate(a:Action,existing:Boolean=false):Boolean {
        if(quota.permits(a,store.pro,existing)) return true
        wall=a.name
        return false
    }
    fun commit(a:Action,count:Int) {
        quota=quota.committed(a,count,store.pro)
        prefs.edit().putString("quota",Data.json.encodeToString(quota)).apply()
        if(count>0 && a!=Action.manual) milestone(false)
    }
    private val launched=now()
    fun milestone(list:Boolean) {
        if(list) {
            val key=week.toString()+rows.joinToString { it.signature }
            if(rows.isEmpty() || prefs.getString("lastList","")==key) return
            prefs.edit().putString("lastList",key).apply()
        }
        val key=if(list) "lists" else "imports"
        val count=prefs.getInt(key,0)+1
        prefs.edit().putInt(key,count).apply()
        if(count>=(if(list) 2 else 1) && now()-launched>=300 && now()-prefs.getLong("review",0)>=2592000 && wall==null && error.isEmpty()) review()
    }
    fun review() {
        val manager=ReviewManagerFactory.create(activity)
        manager.requestReviewFlow().addOnSuccessListener {
            if(!activity.isFinishing && !activity.isDestroyed && wall==null && error.isEmpty()) {
                prefs.edit().putLong("review",now()).apply()
                manager.launchReviewFlow(activity,it)
            }
        }
    }
    fun link(url:String) { runCatching { activity.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse(url))) }.onFailure { error="failed" } }
}
class MainActivity:ComponentActivity() {
    private lateinit var kitchen:Kitchen
    override fun onCreate(savedInstanceState:Bundle?) {
        super.onCreate(savedInstanceState)
        Data.load(this)
        kitchen=Kitchen(this)
        setContent { PanlioTheme { kitchen.Home() } }
    }
    override fun onResume() { super.onResume(); kitchen.store.connect() }
    override fun onDestroy() { kitchen.store.close(); super.onDestroy() }
}
val terra=Color(0xFFD64E2A)
val sage=Color(0xFF2D6E4E)
val honey=Color(0xFFD69422)
val inter=FontFamily(Font(R.font.inter500,FontWeight.Normal),Font(R.font.inter700,FontWeight.Bold))
@Composable fun PanlioTheme(content:@Composable ()->Unit) {
    val scheme=if(isSystemInDarkTheme()) darkColorScheme(background=Color(0xFF181512),surface=Color(0xFF24201B),outline=Color(0xFF352F28),primary=Color(0xFFF28A68),onSurface=Color(0xFFFAF6F0))
        else lightColorScheme(background=Color(0xFFFAF6F0),surface=Color.White,outline=Color(0xFFE8DFD3),primary=terra,onBackground=Color(0xFF1F1B18),onSurface=Color(0xFF1F1B18))
    MaterialTheme(colorScheme=scheme,typography=Typography(bodyLarge=androidx.compose.ui.text.TextStyle(fontFamily=inter,fontSize=16.sp))) {
        Surface(Modifier.fillMaxSize(),color=scheme.background,content=content)
    }
}
@Composable fun Tile(selected:Boolean=false,content:@Composable ColumnScope.()->Unit) {
    Surface(shape=RoundedCornerShape(20.dp),border=BorderStroke(if(selected) 2.dp else 1.dp,if(selected) terra else MaterialTheme.colorScheme.outline)) {
        Column(Modifier.fillMaxWidth().padding(15.dp),verticalArrangement=Arrangement.spacedBy(9.dp),content=content)
    }
}
@Composable fun Heading(s:String) { Text(s,fontFamily=inter,fontWeight=FontWeight.Bold,fontSize=21.sp) }
@Composable fun Pill(label:String,on:Boolean=false,icon:ImageVector?=null,click:()->Unit) {
    Surface(onClick=click,shape=RoundedCornerShape(50),color=if(on) terra else MaterialTheme.colorScheme.outline,contentColor=if(on) Color.White else MaterialTheme.colorScheme.onSurface) {
        Row(Modifier.padding(horizontal=12.dp,vertical=9.dp),verticalAlignment=Alignment.CenterVertically) {
            if(icon!=null) Icon(icon,null,Modifier.size(19.dp).padding(end=3.dp))
            Text(label,fontSize=14.sp)
        }
    }
}
@Composable fun MainButton(label:String,enabled:Boolean=true,click:()->Unit) {
    Button(onClick=click,enabled=enabled,modifier=Modifier.fillMaxWidth(),colors=ButtonDefaults.buttonColors(containerColor=terra,contentColor=Color.White)) {
        Text(label,fontWeight=FontWeight.Bold,modifier=Modifier.padding(vertical=6.dp))
    }
}
@Composable fun Field(label:String,value:String,multi:Boolean=false,change:(String)->Unit) {
    OutlinedTextField(value=value,onValueChange=change,label={ Text(label) },singleLine=!multi,minLines=if(multi) 4 else 1,modifier=Modifier.fillMaxWidth())
}
@Composable fun Flag(label:String,value:Boolean,change:(Boolean)->Unit) {
    Row(verticalAlignment=Alignment.CenterVertically) { Text(label,Modifier.weight(1f)); Switch(checked=value,onCheckedChange=change) }
}
@Composable fun Strip(content:@Composable RowScope.()->Unit) {
    Row(Modifier.horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(7.dp),content=content)
}
@Composable fun Kitchen.Home() {
    BackHandler(page.isNotEmpty() || wall!=null) { back() }
    Column(Modifier.safeDrawingPadding().imePadding()) {
        Header()
        if(page.isEmpty() && tab==1) ListFilters()
        key(page,tab) {
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(16.dp),verticalArrangement=Arrangement.spacedBy(14.dp)) {
                when {
                    page=="settings" -> SettingsView()
                    page=="share" -> ShareView()
                    page=="picker" -> w.suggestions.forEach { r -> Pill(r.title) { update(w.copy(meals=w.meals+(picker to Meal(r.id)))); back() } }
                    page.isNotEmpty() -> ImportView()
                    tab==0 -> PlanView()
                    tab==1 -> GroceryListView()
                    tab==2 -> RecipesView()
                    else -> PantryView()
                }
            }
        }
        if(page.isEmpty()) NavigationBar(windowInsets=WindowInsets(0,0,0,0)) {
            val icons=listOf(Icons.Outlined.DateRange,Icons.Outlined.ShoppingBasket,Icons.Outlined.MenuBook,Icons.Outlined.Kitchen)
            tabs.forEachIndexed { i,key -> NavigationBarItem(selected=tab==i,onClick={ tab=i },icon={ Icon(icons[i],null) },label={ Text(t(key)) }) }
        }
    }
    if(wall!=null) androidx.compose.ui.window.Dialog(
        onDismissRequest={ wall=null },
        properties=androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth=false)
    ) {
        Surface(Modifier.fillMaxSize(),color=MaterialTheme.colorScheme.background) {
            Column(Modifier.safeDrawingPadding().verticalScroll(rememberScrollState()).padding(18.dp),verticalArrangement=Arrangement.spacedBy(13.dp)) {
                PaywallView()
            }
        }
    }
    if(error.isNotEmpty()) AlertDialog(onDismissRequest={ error="" },text={ Text(t(error)) },confirmButton={ TextButton(onClick={ error="" }) { Text("OK") } })
}
@Composable fun Kitchen.Header() {
    var expanded by remember { mutableStateOf(false) }
    fun weekName(i:Int)=when(i) { 0 -> t("week"); 1 -> t("next"); else -> java.time.LocalDate.ofEpochDay(Workspace.monday+i*7L).toString() }+
        if(i>0 && !store.pro && w.weekMeals(Workspace.monday+i*7).isEmpty()) " 🔒" else ""
    Row(Modifier.fillMaxWidth().padding(horizontal=12.dp,vertical=6.dp),verticalAlignment=Alignment.CenterVertically) {
        Text("Panlio",fontFamily=FontFamily.Serif,fontSize=30.sp,fontWeight=FontWeight.Bold)
        Spacer(Modifier.width(10.dp))
        if(page.isEmpty()) {
            Box(Modifier.weight(1f)) {
                Pill(weekName((week-Workspace.monday)/7)+" ⌄") { expanded=true }
                DropdownMenu(expanded=expanded,onDismissRequest={ expanded=false }) {
                    for(i in w.weekOffsets()) DropdownMenuItem(text={ Text(weekName(i)) },onClick={
                        expanded=false
                        val n=Workspace.monday+i*7
                        if(i==0 || gate(Action.next,w.weekMeals(n).isNotEmpty())) { week=n; day=0 }
                    })
                }
            }
            IconButton(onClick={ page="share" }) { Icon(Icons.Outlined.Share,t("share")) }
            IconButton(onClick={ page="settings" }) { Icon(Icons.Outlined.Settings,t("settings")) }
        } else {
            Spacer(Modifier.weight(1f))
            IconButton(onClick={ back() }) { Icon(Icons.Outlined.Close,t("cancel")) }
        }
    }
}
