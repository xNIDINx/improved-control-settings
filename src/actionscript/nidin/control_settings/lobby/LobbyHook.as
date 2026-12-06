package nidin.control_settings.lobby
{
   import flash.display.DisplayObjectContainer;
   import flash.events.IEventDispatcher;
   import net.wg.data.constants.generated.LAYER_NAMES;
   import net.wg.infrastructure.base.AbstractView;
   import net.wg.infrastructure.events.LoaderEvent;
   import net.wg.infrastructure.events.LifeCycleEvent;
   import net.wg.infrastructure.interfaces.IManagedContent;
   import net.wg.infrastructure.interfaces.ISimpleManagedContainer;
   import net.wg.infrastructure.interfaces.IView;
   import net.wg.infrastructure.managers.impl.ContainerManagerBase;
   import nidin.control_settings.settings.SettingsWrapper;

   public class LobbyHook extends AbstractView
   {
      public static const SETTINGS_WINDOW_LINKAGE:String = "settingsWindow";

      public var getProfiles:Function;

      public var saveProfiles:Function;

      public var isDigitalSensitivityEnabled:Function;
      public var isModEnabled:Function;

      public var isSliderPositionsEnabled:Function;

      public var onBridgeReady:Function;

      private var settingsWrapper:SettingsWrapper = null;
      private var wrappedWindow:IView = null;
      private var viewLoader:IEventDispatcher = null;
      private var bridgeParent:DisplayObjectContainer = null;
      private var closing:Boolean = false;

      public function LobbyHook()
      {
         super();
      }

      public function as_setProfiles(param1:Object) : void
      {
         if(this.settingsWrapper != null)
         {
            this.settingsWrapper.setProfiles(param1);
         }
      }

      public function as_refreshSettings() : void
      {
         if(this.settingsWrapper != null)
         {
            // Python calls this after the complete native SettingsWindow._update,
            // including the final common provider assignment in as_setData.
            this.settingsWrapper.refreshSettings(true);
         }
      }

      public function getProfilesS() : Object
      {
         return this.getProfiles != null ? this.getProfiles() : {};
      }

      public function as_setModEnabled(enabled:Boolean) : void
      {
         if(!enabled && this.settingsWrapper != null)
         {
            try
            {
               this.settingsWrapper.deactivate();
            }
            finally
            {
               this.settingsWrapper = null;
            }
         }
         else if(enabled && this.wrappedWindow != null && this.settingsWrapper == null)
         {
            this.settingsWrapper = new SettingsWrapper(this.wrappedWindow,this);
         }
      }

      public function isDigitalSensitivityEnabledS() : Boolean
      {
         return this.isDigitalSensitivityEnabled == null || Boolean(this.isDigitalSensitivityEnabled());
      }

      public function isSliderPositionsEnabledS() : Boolean
      {
         return this.isSliderPositionsEnabled != null && Boolean(this.isSliderPositionsEnabled());
      }

      public function saveProfilesS(param1:Object) : Boolean
      {
         if(this.saveProfiles != null)
         {
            return Boolean(this.saveProfiles(param1));
         }
         return false;
      }

      private function _getContainer(param1:String) : ISimpleManagedContainer
      {
         return App.containerMgr.getContainer(LAYER_NAMES.LAYER_ORDER.indexOf(param1));
      }

      override protected function onPopulate() : void
      {
         super.onPopulate();
         var containerManager:ContainerManagerBase = App.containerMgr as ContainerManagerBase;
         this.viewLoader = containerManager.loader as IEventDispatcher;
         this.viewLoader.addEventListener(LoaderEvent.VIEW_LOADED,this.onViewLoaded,false,0,true);
         // The hook can finish loading after a settings window has opened.
         // Windows are wrapped managed content, including in the battle app.
         for each(var layer:String in [LAYER_NAMES.VIEWS,LAYER_NAMES.WINDOWS,LAYER_NAMES.FULLSCREEN_WINDOWS])
         {
            var container:DisplayObjectContainer = this._getContainer(layer) as DisplayObjectContainer;
            if(container == null)
            {
               continue;
            }
            for(var index:int = 0; index < container.numChildren; index++)
            {
               var content:IManagedContent = container.getChildAt(index) as IManagedContent;
               if(content != null)
               {
                  this.processView(content.sourceView);
               }
            }
         }
      }

      override protected function onBeforeDispose() : void
      {
         // Native disposal can finish on the next frame. Ignore loader events
         // and the populate callback as soon as destruction has started.
         this.closing = true;
         super.onBeforeDispose();
      }

      override protected function onDispose() : void
      {
         for each(var cleanup:Function in [this.detachLoader,this.releaseSettingsWindow,this.detachBridge])
         {
            try
            {
               cleanup();
            }
            catch(error:Error)
            {
               trace("[nidin.control_settings] Bridge cleanup failed: " + error.getStackTrace());
            }
         }
         super.onDispose();
      }

      override protected function nextFrameAfterPopulateHandler() : void
      {
         if(this.closing || App.instance == null)
         {
            return;
         }
         super.nextFrameAfterPopulateHandler();
         this.bridgeParent = App.instance as DisplayObjectContainer;
         if(parent != this.bridgeParent)
         {
            this.bridgeParent.addChild(this);
         }
         // While settings are open, the bridge lives on App. Wulf still owns an empty window in
         // OVERLAY. Python hides and moves only that empty wrapper to the
         // hidden service layer after native population/show.
         if(this.onBridgeReady != null)
         {
            this.onBridgeReady();
         }
         // Reparenting bypasses the managed container's normal removal path.
         // Restore native modal focus now, including the settings dimmer,
         // instead of leaving it on this bridge until the first mouse click.
         App.containerMgr.updateFocus();
      }

      private function onViewLoaded(param1:LoaderEvent) : void
      {
         this.processView(param1.view as IView);
      }

      private function processView(param1:IView) : void
      {
         if(!this.closing && param1 != null && !param1.isDisposed() &&
            param1 != this.wrappedWindow && param1.as_config != null &&
            param1.as_config.alias == SETTINGS_WINDOW_LINKAGE)
         {
            this.releaseSettingsWindow();
            this.wrappedWindow = param1;
            param1.addEventListener(LifeCycleEvent.ON_BEFORE_DISPOSE,this.onSettingsWindowDisposed);
            if(this.isModEnabled == null || Boolean(this.isModEnabled()))
            {
               this.settingsWrapper = new SettingsWrapper(param1,this);
            }
         }
      }

      private function onSettingsWindowDisposed(event:LifeCycleEvent) : void
      {
         if(event.target === this.wrappedWindow)
         {
            this.releaseSettingsWindow();
         }
      }

      private function releaseSettingsWindow() : void
      {
         var window:IView = this.wrappedWindow;
         var wrapper:SettingsWrapper = this.settingsWrapper;
         this.settingsWrapper = null;
         this.wrappedWindow = null;
         try
         {
            if(window != null)
            {
               window.removeEventListener(LifeCycleEvent.ON_BEFORE_DISPOSE,this.onSettingsWindowDisposed);
            }
         }
         finally
         {
            if(wrapper != null)
            {
               wrapper.dispose();
            }
         }
      }

      private function detachLoader() : void
      {
         // Keep the original dispatcher: App.containerMgr may be replaced or
         // already unavailable while this application is being torn down.
         var loader:IEventDispatcher = this.viewLoader;
         this.viewLoader = null;
         if(loader != null)
         {
            loader.removeEventListener(LoaderEvent.VIEW_LOADED,this.onViewLoaded);
         }
      }

      private function detachBridge() : void
      {
         var host:DisplayObjectContainer = this.bridgeParent;
         this.bridgeParent = null;
         // The native container owns the original wrapper, not this new parent.
         if(host != null && parent === host)
         {
            host.removeChild(this);
         }
      }
   }
}
