package com.lauraco.panlio

import androidx.compose.runtime.*
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.animation.Crossfade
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
fun timestamp(seconds:Long):String=DateFormat.getDateTimeInstance(DateFormat.MEDIUM,DateFormat.SHORT).format(if (seconds == 0L) Date() else Date(seconds*1000))

class Kitchen(val activity:MainActivity) {
    val store=SubscriptionStore(activity.applicationContext)
    val prefs=activity.getSharedPreferences("usage",0)
    private val file=AtomicFile(File(activity.filesDir,"workspace.mealpack"))
    var error by mutableStateOf("")
    private val language = defaultLanguage()

    private fun defaultLanguage(): String {
        val locale = Locale.getDefault()
        val code = locale.language
        if (code == "zh") return if (locale.country in listOf("TW","HK","MO")) "zh-Hant" else "zh-Hans"
        if (code == "pt") return "pt-BR"
        return code.takeIf { it in languages } ?: "en"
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
    var stockId by mutableStateOf("")
    var stockDraft by mutableStateOf<Lot?>(null)
    var feedback by mutableStateOf("")
    fun openLot(id:String, initial:Lot?=null) {
        stockId=id
        stockDraft=initial
        page="stock"
    }
    fun ingredient(name:String) = Data.catalog.displayNames[w.language]?.get(name) ?: name.replaceFirstChar { it.uppercase() }
    fun serves(count:Rational) = t("serves").replace("{n}",CulinaryUnitFormatter.number(count))
    fun time(r:Recipe) = t("minutes").replace("{n}",(r.prepMinutes+r.cookMinutes).toString())
    fun tap() { activity.window.decorView.performHapticFeedback(android.view.HapticFeedbackConstants.CLOCK_TICK) }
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
val sage: Color @Composable get() = if (isSystemInDarkTheme()) Color(0xFF6BC492) else Color(0xFF2D6E4E)
val muted: Color @Composable get() = if (isSystemInDarkTheme()) Color(0xFFA39A90) else Color(0xFF7A7269)
val trough: Color @Composable get() = if (isSystemInDarkTheme()) Color(0xFF2A251F) else Color(0xFFF1E8DC)
val honey: Color @Composable get() = if (isSystemInDarkTheme()) Color(0xFFF6C86D) else Color(0xFF945E00)
val ochre=Color(0xFFD69422)
@Composable fun Badge(text:String, color:Color) {
    Text(text,Modifier.background(color.copy(alpha=.11f),RoundedCornerShape(12.dp)).padding(horizontal=9.dp,vertical=6.dp),
        fontSize=13.sp,lineHeight=17.sp,color=color,fontFamily=inter)
}
val inter=FontFamily(Font(R.font.inter500,FontWeight.Normal),Font(R.font.inter700,FontWeight.Bold))
@Composable fun PanlioTheme(content:@Composable ()->Unit) {
    val scheme=if(isSystemInDarkTheme()) darkColorScheme(background=Color(0xFF181512),surface=Color(0xFF24201B),outline=Color(0xFF3E372F),primary=Color(0xFFF28A68),onSurface=Color(0xFFFAF6F0))
        else lightColorScheme(background=Color(0xFFFAF6F0),surface=Color.White,outline=Color(0xFFE8DFD3),primary=Color(0xFFAE3A18),onBackground=Color(0xFF1F1B18),onSurface=Color(0xFF1F1B18))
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
    Surface(onClick=click,shape=RoundedCornerShape(50),color=if(on) Color(0xFFBE421F) else trough,contentColor=if(on) Color.White else MaterialTheme.colorScheme.onSurface) {
        Row(Modifier.padding(horizontal=12.dp,vertical=9.dp),verticalAlignment=Alignment.CenterVertically) {
            if(icon!=null) Icon(icon,null,Modifier.size(19.dp).padding(end=3.dp))
            Text(label,fontSize=14.sp,maxLines=1,overflow=androidx.compose.ui.text.style.TextOverflow.Ellipsis)
        }
    }
}
@Composable fun MainButton(label:String,enabled:Boolean=true,click:()->Unit) {
    Button(onClick=click,enabled=enabled,modifier=Modifier.fillMaxWidth(),colors=ButtonDefaults.buttonColors(containerColor=Color(0xFFBE421F),contentColor=Color.White)) {
        Text(label,fontWeight=FontWeight.Bold,modifier=Modifier.padding(vertical=6.dp))
    }
}
@Composable fun Field(label:String,value:String,multi:Boolean=false,decimal:Boolean=false,change:(String)->Unit) {
    val focus = LocalFocusManager.current
    val options = KeyboardOptions(
        keyboardType=if (decimal) KeyboardType.Decimal else KeyboardType.Text,
        imeAction=if (multi) ImeAction.Default else ImeAction.Done
    )
    OutlinedTextField(keyboardOptions=options,keyboardActions=KeyboardActions(onDone={ focus.clearFocus() }),value=value,onValueChange=change,label={ Text(label) },singleLine=!multi,minLines=if(multi) 4 else 1,modifier=Modifier.fillMaxWidth())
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
        key(page) {
            Box(Modifier.weight(1f).fillMaxWidth()) {
                when (page) {
                    "" -> Crossfade(targetState=tab,label="tabs") { screen ->
                        when (screen) {
                            1 -> GroceryListView()
                            2 -> RecipesView()
                            3 -> PantryView()
                            else -> ScrollPage { PlanView() }
                        }
                    }
                    "picker" -> RecipesView(picking=true)
                    else -> ScrollPage {
                        when (page) {
                            "settings" -> SettingsView()
                            "share" -> ShareView()
                            "stock" -> LotEditor(stockId)
                            "budget" -> BudgetEditor()
                            "add_item" -> ItemEditor()
                            "filters" -> Filters()
                            "recipe" -> draft?.let { CookMode(it) }
                            "schedule" -> draft?.let { Schedule(it) }
                            else -> ImportView()
                        }
                    }
                }
            }
        }
        if (page.isEmpty() && tab==0 && w.weekMeals(week).isNotEmpty()) {
            Box(Modifier.padding(horizontal=16.dp,vertical=8.dp)) {
                MainButton(t("build_list")) { tap(); tab=1; milestone(true) }
            }
        }
        HorizontalDivider(color=MaterialTheme.colorScheme.outline)
        if(page.isEmpty()) NavigationBar(containerColor=MaterialTheme.colorScheme.surface,windowInsets=WindowInsets(0,0,0,0)) {
            val icons=listOf(Icons.Outlined.DateRange,Icons.Outlined.ShoppingBasket,Icons.Outlined.MenuBook,Icons.Outlined.Kitchen)
            tabs.forEachIndexed { i,key -> NavigationBarItem(selected=tab==i,onClick={ tap(); tab=i },colors=NavigationBarItemDefaults.colors(selectedIconColor=terra,selectedTextColor=terra,unselectedIconColor=muted,unselectedTextColor=muted,indicatorColor=Color.Transparent),icon={ Icon(icons[i],null) },label={ Text(t(key)) }) }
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
            Box(Modifier.fillMaxSize().safeDrawingPadding().padding(12.dp),contentAlignment=Alignment.TopEnd) {
                RoundButton(Icons.Outlined.Close,t("cancel")) { wall=null }
            }
        }
    }
    if(error.isNotEmpty()) AlertDialog(onDismissRequest={ error="" },text={ Text(t(error)) },confirmButton={ TextButton(onClick={ error="" }) { Text(t("done")) } })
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
            RoundButton(Icons.Outlined.Share,t("share")) { page="share" }
            RoundButton(Icons.Outlined.Settings,t("settings")) { page="settings" }
        } else {
            Spacer(Modifier.weight(1f))
            IconButton(onClick={ back() }) { Icon(Icons.Outlined.Close,t("cancel")) }
        }
    }
}

@Composable fun ScrollPage(content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement=Arrangement.spacedBy(14.dp),content=content)
}

@Composable fun RoundButton(icon:ImageVector,label:String,click:()->Unit) {
    IconButton(onClick=click,modifier=Modifier.size(44.dp)) {
        Box(Modifier.size(38.dp).background(MaterialTheme.colorScheme.surface,CircleShape)
            .border(1.dp,MaterialTheme.colorScheme.outline,CircleShape),contentAlignment=Alignment.Center) {
            Icon(icon,label,Modifier.size(20.dp))
        }
    }
}
